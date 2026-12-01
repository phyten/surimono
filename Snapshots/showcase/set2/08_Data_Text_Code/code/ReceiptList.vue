<script setup lang="ts">
import { computed, ref } from 'vue';

type Receipt = { code: string; room: string; returned: boolean };
const query = ref('');
const onlyOpen = ref(true);
const receipts = ref<Receipt[]>([
  { code: 'VU-01', room: '紙棚', returned: false },
  { code: 'VU-02', room: '布棚', returned: true },
  { code: 'VU-03', room: '模型棚', returned: false },
]);
const visible = computed(() => receipts.value.filter(item =>
  (!onlyOpen.value || !item.returned) &&
  `${item.code} ${item.room}`.includes(query.value.trim())
));
</script>

<template>
  <section aria-labelledby="receipt-heading">
    <h1 id="receipt-heading">架空の貸出札</h1>
    <label>番号または区画 <input v-model="query" /></label>
    <label><input v-model="onlyOpen" type="checkbox" /> 未返却のみ</label>
    <p>{{ visible.length }} 件</p>
    <ul v-if="visible.length">
      <li v-for="item in visible" :key="item.code">
        <code>{{ item.code }}</code> {{ item.room }}
        <span>{{ item.returned ? '返却済' : '未返却' }}</span>
      </li>
    </ul>
    <p v-else>該当する札はありません。</p>
  </section>
</template>

<style scoped>
section { max-width: 42rem; line-height: 1.7; }
label { display: block; margin-block: 0.75rem; }
li { padding-block: 0.3rem; }
code { font-variant-numeric: tabular-nums; }
</style>

<!-- T32 架空貸出札の絞込み画面。この例の値と役割名は全て架空。 -->
<!-- 表示確認: コメント、文字列、型名、演算子の色を個別に見る。 -->
<!-- 表示確認: タブ/空白による階層が保たれ、空行が消えない。 -->
<!-- 表示確認: 長い識別子を含む行がページの右外へ欠けない。 -->
<!-- 境界条件: 空の入力と最小の1件を区別して読む。 -->
<!-- 境界条件: 同じ識別子、同じ優先度、同じ時刻の扱いを見る。 -->
<!-- レビュー観点: 失敗時に元の値を残す場所を確認する。 -->
<!-- レビュー観点: 並べ替えの前後で同じ件数が残るかを考える。 -->
<!-- 架空パス: /fictional/archive/reading-room/2091/05/revision-02/ -->
<!-- 長い語: internationalization_reconciliation_preservation_boundary -->
<!-- 文字: 全角ＡＢＣ１２３ と 半角ABC123、日本語の括弧（試作）。 -->
<!-- 末尾識別子: T32-END -->
