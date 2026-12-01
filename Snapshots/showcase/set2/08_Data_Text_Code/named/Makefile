# 架空の資料束を作るための規則の読取り例。
# 実行は不要。レシピの行頭は本物のタブである。
.PHONY: help report inspect
PAPER := A4
EDITION ?= 2
PARTS := introduction methods observations appendix

help:
	@printf '%s\n' '架空の原稿: report / inspect'

report:
	@printf '用紙=%s 版=%s\n' '$(PAPER)' '$(EDITION)'

inspect:
	@printf '%s\n' $(PARTS)

define NOTE
札番号と章番号を別々に保持する。
目次と本文の順序をそろえる。
endef

# 次の依存関係は紙面上の読取り例である。
archive: title contents body references
title contents body references:
	@printf '確認: %s\n' '$@'

# END-MAKEFILE
