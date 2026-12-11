'use strict';
const status = document.getElementById('status');
const preview = document.getElementById('preview');
document.getElementById('read').addEventListener('click', async () => {
  preview.textContent = '';
  try {
    const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
    if (!tab || tab.id === undefined) throw new Error('表示中のページがありません。');
    const results = await browser.scripting.executeScript({ target: { tabId: tab.id }, func: () => {
      const root = document.querySelector('article, main, [role="main"]') || document.body;
      return root ? root.innerText : '';
    }});
    const text = results[0]?.result || '';
    if (!text.trim()) throw new Error('本文を取得できませんでした。');
    preview.textContent = text.slice(0, 2000);
    status.textContent = text.length > 2000 ? '本文の先頭2000文字を表示しています。翻訳は未接続です。' : '本文を取得しました。翻訳は未接続です。';
  } catch (error) { status.textContent = `取得できません: ${error.message}`; }
});
