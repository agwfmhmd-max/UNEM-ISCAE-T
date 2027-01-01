// Study pages use the existing login session. Keep study tracks in memory only.
(() => {
  "use strict";
  const gate = window.UNEM_GATE;
  if (!gate) return;
  function studyLevels(record) {
    if (!record || record.promo) return [];
    var seen = new Set(), list = [];
    var source = Array.isArray(record.enrollments) ? record.enrollments : [record];
    source.forEach(function (row) {
      var spec = String(row?.spec || "").trim().toUpperCase();
      var level = String(row?.level || "").trim().toUpperCase();
      if (!/^[A-Z0-9_]+$/.test(spec) || !/^(L[123]|M[12])$/.test(level)) return;
      var key = spec + ":" + level;
      if (seen.has(key)) return;
      seen.add(key);
      list.push({spec: spec, level: level});
    });
    return list;
  }
  function matchesStudyLevel(scope, track, level) {
    var l = String(level || "").trim().toUpperCase();
    function canonical(value) {
      var code = String(value || "").trim().toUpperCase();
      // The schedule service stores RT as RIT. Keep the registration code unchanged.
      if (code === "RIT") return "RT";
      return /^M[12]$/.test(l) ? code.replace(/^MASTER[ _-]/, "") : code;
    }
    return scope.level === l && canonical(scope.spec) === canonical(track);
  }

  // Use the same session as the gate on both pages. This lookup never requests grades.
  async function refreshLevels(reg) {
    const token = localStorage.getItem("unem_community_token");
    const session = localStorage.getItem("unem_student_session_id");
    if (!token || !session || gate.student()?.reg !== reg) return null;
    const mobile = navigator.userAgentData?.mobile ||
      /Android|iPhone|iPad|iPod|Mobile|Windows Phone/i.test(navigator.userAgent) ||
      (/Macintosh/i.test(navigator.userAgent) && navigator.maxTouchPoints > 1);
    const response = await fetch("/api/student?levelsOnly=1", {
      method: "POST", cache: "no-store", signal: AbortSignal.timeout(8500),
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token, session, device: mobile ? "phone" : "computer" })
    });
    if (!response.ok) return null;
    const account = await response.json();
    return account.status === "approved" && account.reg === reg && gate.student()?.reg === reg &&
      localStorage.getItem("unem_community_token") === token ? account : null;
  }

  async function verifiedTracks() {
    const reg = gate.student()?.reg;
    if (!reg) return null;
    // Run alongside the normal gate request. A late response cannot cross an account change.
    const [account, levels] = await Promise.all([gate.ready, refreshLevels(reg).catch(() => null)]);
    if (account?.status !== "approved" || account.reg !== reg || gate.student()?.reg !== reg) return null;
    const record = levels?.reg === reg && Array.isArray(levels.enrollments)
      ? { ...account, enrollments: levels.enrollments } : account;
    const previous = JSON.stringify(studyLevels(record));
    let last = Date.now(), busy = false;
    async function recheck() {
      if (document.hidden || busy || Date.now() - last < 15000 || gate.student()?.reg !== account.reg) return;
      busy = true;
      last = Date.now();
      const next = await refreshLevels(account.reg).catch(() => null);
      busy = false;
      if (next && JSON.stringify(studyLevels(next)) !== previous) location.reload();
    }
    // Re-read when returning to the page and after roster changes during a long visit.
    document.addEventListener("visibilitychange", recheck);
    const timer = setInterval(recheck, 240000 + Math.random() * 30000);
    window.addEventListener("pagehide", () => {
      clearInterval(timer);
      document.removeEventListener("visibilitychange", recheck);
    }, { once: true });
    return record;
  }
  window.UNEM_STUDY = { studyLevels, matchesStudyLevel, ready: verifiedTracks() };
})();
