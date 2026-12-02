(() => {
  let lastSentKey = "";
  let checkTimer = null;

  function parseGameFromUrl() {
    const m = location.pathname.match(/\/game\/(?:(live|daily)\/)?(\d+)/);
    if (!m) return null;
    return { gameType: m[1] || "live", gameId: m[2] };
  }

  function isGameOverVisible() {
    if (document.querySelector('[class*="game-over"], [data-cy*="game-over"]')) {
      return true;
    }
    const buttons = document.querySelectorAll("button, a");
    for (let i = 0; i < buttons.length; i++) {
      const txt = (buttons[i].textContent || "").trim();
      if (txt === "Game Review" || txt === "Rematch") {
        const rect = buttons[i].getBoundingClientRect();
        if (rect.width > 0 && rect.height > 0) return true;
      }
    }
    return false;
  }

  function checkGameOver() {
    const info = parseGameFromUrl();
    if (!info || !info.gameId) return;
    if (!isGameOverVisible()) return;
    if (info.gameId === lastSentKey) return;
    lastSentKey = info.gameId;

    chrome.runtime.sendMessage({
      type: "paithosh_game_over",
      payload: {
        url: `https://www.chess.com/game/${info.gameType}/${info.gameId}`,
        gameId: info.gameId,
        gameType: info.gameType
      }
    });
  }

  const observer = new MutationObserver(() => {
    if (checkTimer) clearTimeout(checkTimer);
    checkTimer = setTimeout(checkGameOver, 200);
  });

  observer.observe(document.documentElement || document.body, {
    childList: true,
    subtree: true
  });

  setInterval(checkGameOver, 1000);
})();
