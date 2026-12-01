# frozen_string_literal: true

# 公開予約の状態遷移を読むための教材。
#
# このファイルは、渡された値から次の状態を計算するだけである。
# ファイル操作、外部通信、実際の公開、予約実行は行わない。
# 時刻は呼出し側が整数で渡すため、実時間への依存もない。
#
# 状態:
#   draft     原稿を変更できる
#   review    内容を固定して確認を待つ
#   approved  同じ内容について承認が得られた
#   scheduled 公開時刻が決まっている
#   published 公開済み
#
# 原稿を変更すると、以前の承認は新しい内容へ引き継がない。
# 公開後の変更は新しい版の下書きとして扱う。

module PublicationWorkflow
  STATES = %i[draft review approved scheduled published].freeze

  class InvalidTransition < StandardError; end
  class InvalidInput < StandardError; end

  # 文字列はコピーして凍結し、呼出し側の変更を受けないようにする。
  def self.frozen_text(value, field)
    unless value.is_a?(String) && !value.strip.empty?
      raise InvalidInput, "#{field} must be a nonempty string"
    end

    value.dup.freeze
  end

  class Document
    attr_reader :id, :organization_id, :revision, :state
    attr_reader :source_hash, :approved_hash, :scheduled_at
    attr_reader :published_at, :history

    def initialize(
      id:,
      organization_id:,
      source_hash:,
      revision: 1,
      state: :draft,
      approved_hash: nil,
      scheduled_at: nil,
      published_at: nil,
      history: []
    )
      raise InvalidInput, 'unknown state' unless STATES.include?(state)
      raise InvalidInput, 'revision must be positive' unless revision.is_a?(Integer) && revision.positive?

      @id = PublicationWorkflow.frozen_text(id, :id)
      @organization_id = PublicationWorkflow.frozen_text(organization_id, :organization_id)
      @source_hash = PublicationWorkflow.frozen_text(source_hash, :source_hash)
      @approved_hash = approved_hash&.dup&.freeze
      @revision = revision
      @state = state
      @scheduled_at = scheduled_at
      @published_at = published_at
      @history = history.map { |entry| entry.dup.freeze }.freeze
      validate_invariants!
      freeze
    end

    def to_h
      {
        id: id,
        organization_id: organization_id,
        revision: revision,
        state: state,
        source_hash: source_hash,
        approved_hash: approved_hash,
        scheduled_at: scheduled_at,
        published_at: published_at,
        history: history
      }
    end

    def with(**changes)
      self.class.new(**to_h.merge(changes))
    end

    private

    def validate_invariants!
      if %i[approved scheduled published].include?(state) && approved_hash != source_hash
        raise InvalidInput, 'approved content does not match current content'
      end

      if state == :scheduled && !scheduled_at.is_a?(Integer)
        raise InvalidInput, 'a scheduled document requires a publication time'
      end

      if state == :published && !published_at.is_a?(Integer)
        raise InvalidInput, 'a published document requires a publication timestamp'
      end
    end
  end

  Actor = Struct.new(:id, :organization_id, :may_review, keyword_init: true)
  Event = Struct.new(:type, :time, :source_hash, :scheduled_at, keyword_init: true)

  def self.authorize!(document, actor)
    return if actor.organization_id == document.organization_id

    raise InvalidTransition, 'the actor belongs to a different organization'
  end

  def self.require_state!(document, *states)
    return if states.include?(document.state)

    raise InvalidTransition, "cannot apply the event in #{document.state}"
  end

  def self.require_time!(time)
    return if time.is_a?(Integer) && time >= 0

    raise InvalidInput, 'time must be a nonnegative integer'
  end

  # 状態遷移の中央の入口。変更した Document を返す。
  # 入力 document 自体は凍結済みであり変更しない。
  def self.apply(document, event, actor)
    authorize!(document, actor)
    require_time!(event.time)
    changes = case event.type
              when :edit
                edit_changes(document, event)
              when :submit
                require_state!(document, :draft)
                { state: :review }
              when :reject
                require_state!(document, :review)
                require_reviewer!(actor)
                { state: :draft }
              when :approve
                require_state!(document, :review)
                require_reviewer!(actor)
                { state: :approved, approved_hash: document.source_hash }
              when :schedule
                schedule_changes(document, event)
              when :cancel_schedule
                require_state!(document, :scheduled)
                { state: :approved, scheduled_at: nil }
              when :publish
                publish_changes(document, event)
              else
                raise InvalidInput, 'unknown event'
              end

    entry = "#{event.time}:#{event.type}:#{actor.id}:revision=#{document.revision}"
    document.with(**changes, history: document.history + [entry])
  end

  def self.require_reviewer!(actor)
    return if actor.may_review == true

    raise InvalidTransition, 'review permission is required'
  end

  def self.edit_changes(document, event)
    require_state!(document, :draft, :approved, :scheduled, :published)
    source = frozen_text(event.source_hash, :source_hash)
    {
      state: :draft,
      revision: document.revision + 1,
      source_hash: source,
      approved_hash: nil,
      scheduled_at: nil,
      published_at: nil
    }
  end

  def self.schedule_changes(document, event)
    require_state!(document, :approved)
    require_time!(event.scheduled_at)
    unless event.scheduled_at > event.time
      raise InvalidTransition, 'the scheduled time must be in the future'
    end

    { state: :scheduled, scheduled_at: event.scheduled_at }
  end

  def self.publish_changes(document, event)
    require_state!(document, :approved, :scheduled)
    if document.state == :scheduled && event.time < document.scheduled_at
      raise InvalidTransition, 'the scheduled time has not arrived'
    end

    { state: :published, published_at: event.time, scheduled_at: nil }
  end

  def self.describe(document)
    [
      "id=#{document.id}",
      "revision=#{document.revision}",
      "state=#{document.state}",
      "approved=#{document.approved_hash == document.source_hash}",
      "history_entries=#{document.history.length}"
    ].join(' ')
  end

  # 架空の番号とハッシュを使用する。暗号学的な計算の例ではない。
  def self.demo
    editor = Actor.new(id: 'editor-1', organization_id: 'demo', may_review: false)
    reviewer = Actor.new(id: 'reviewer-2', organization_id: 'demo', may_review: true)
    initial = Document.new(id: 'paper-1', organization_id: 'demo', source_hash: 'demo-content-v1')
    submitted = apply(initial, Event.new(type: :submit, time: 10), editor)
    approved = apply(submitted, Event.new(type: :approve, time: 20), reviewer)
    scheduled = apply(approved, Event.new(type: :schedule, time: 30, scheduled_at: 100), editor)
    published = apply(scheduled, Event.new(type: :publish, time: 100), editor)
    revised = apply(published, Event.new(type: :edit, time: 110, source_hash: 'demo-content-v2'), editor)
    [initial, submitted, approved, scheduled, published, revised]
  end
end

if $PROGRAM_NAME == __FILE__
  PublicationWorkflow.demo.each do |document|
    puts PublicationWorkflow.describe(document)
  end
end
