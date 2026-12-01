# 架空原稿のファイル配置を示すためだけの例。
# FROM scratch は空の土台であり、外部イメージを取得しない。
FROM scratch AS package
LABEL purpose="fictional-document-fixture"
LABEL edition="2"
WORKDIR /paper

# 下のCOPY元は構文確認用であり、ビルド用には同梱しない。
COPY introduction.txt /paper/introduction.txt
COPY catalog.json /paper/catalog.json
COPY assets/ /paper/assets/

ENV PAPER_SIZE=A4
ENV LANGUAGE_CODE=ja
ENV FICTIONAL_DATA=true

# 表示時にはコンテナを起動しない。
# 長い行でも引用符の終端を欠かさない。
LABEL description="札の本文と補助図を分けて保管する架空の束。ネットワークへの接続はない。"

# 命令の種類を確認するための最終段。
FROM scratch AS final
COPY --from=package /paper/ /paper/
USER 65534:65534

# END-DOCKERFILE
