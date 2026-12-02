chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (!msg || msg.type !== "paithosh_game_over") return;
  fetch("http://127.0.0.1:47821/game-over", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(msg.payload || {})
  })
    .then(r => sendResponse({ ok: r.ok }))
    .catch(() => sendResponse({ ok: false }));
  return true;
});
