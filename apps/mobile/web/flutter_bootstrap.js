{{flutter_js}}
{{flutter_build_config}}

// Barre de progression de l'écran de démarrage : téléchargement de l'app, puis démarrage du moteur.
// Elle s'arrête à 60 % : l'écran de démarrage de l'app reprend la barre au même endroit jusqu'au bout.
(function () {
  var bar = document.getElementById('xim-bar');
  var p = 0.04;
  var target = 0.4;
  function set(v) {
    p = Math.min(v, 0.6);
    window.ximProgress = p;
    if (bar) bar.style.width = (p * 100).toFixed(1) + '%';
  }
  set(p);
  // Avance en douceur vers l'étape en cours, sans jamais l'atteindre tant qu'elle n'est pas finie
  var tick = setInterval(function () { set(p + (target - p) * 0.05); }, 80);
  _flutter.loader.load({
    serviceWorkerSettings: { serviceWorkerVersion: {{flutter_service_worker_version}} },
    onEntrypointLoaded: async function (engineInitializer) {
      set(Math.max(p, 0.42));
      target = 0.55;
      var appRunner = await engineInitializer.initializeEngine();
      set(Math.max(p, 0.55));
      target = 0.6;
      await appRunner.runApp();
      clearInterval(tick);
      set(0.6);
    },
  });
})();
