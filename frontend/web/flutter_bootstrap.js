{{flutter_js}}
{{flutter_build_config}}

(function () {
  "use strict";

  var firstFrameRendered = false;
  var startupRoot = document.getElementById("flutter-startup");
  var startupStatus = document.getElementById("flutter-startup-status");

  // The loading screen in the app's languages. The language chosen in the app is stored
  // encrypted, so this follows the browser's languages and otherwise the app's default,
  // Russian.
  var startupText = {
    ru: {
      loading: "Загружаем Mushukistan…",
      preparing: "Готовим Mushukistan…",
      loadingApp: "Загружаем приложение…",
      starting: "Запускаем приложение…",
      failed: "Не удалось запустить Mushukistan.",
      slow: "Загрузка идёт дольше обычного.",
      retry: "Повторить",
    },
    uz: {
      loading: "Mushukistan yuklanmoqda…",
      preparing: "Mushukistan tayyorlanmoqda…",
      loadingApp: "Ilova yuklanmoqda…",
      starting: "Ilova ishga tushirilmoqda…",
      failed: "Mushukistanni ishga tushirib boʻlmadi.",
      slow: "Yuklash odatdagidan uzoq davom etmoqda.",
      retry: "Qayta urinish",
    },
    en: {
      loading: "Loading Mushukistan…",
      preparing: "Preparing Mushukistan…",
      loadingApp: "Loading the application…",
      starting: "Starting the application…",
      failed: "Mushukistan could not start.",
      slow: "This is taking longer than expected.",
      retry: "Try again",
    },
  };

  function startupLanguage() {
    var preferred = navigator.languages || [navigator.language || ""];
    for (var i = 0; i < preferred.length; i += 1) {
      var code = String(preferred[i] || "").toLowerCase().slice(0, 2);
      if (startupText[code]) {
        return code;
      }
    }
    return "ru";
  }

  var startupLang = startupLanguage();
  var text = startupText[startupLang];

  function setText(id, value) {
    var element = document.getElementById(id);
    if (element) {
      element.textContent = value;
    }
  }

  setText("flutter-startup-status", text.loading);
  setText("flutter-startup-slow", text.slow);
  setText("flutter-startup-retry", text.retry);

  function logStage(stage, details) {
    if (details === undefined) {
      console.info("[Mushukistan startup] " + stage);
    } else {
      console.info("[Mushukistan startup] " + stage, details);
    }
  }

  function setStatus(message) {
    if (startupStatus) {
      startupStatus.textContent = message;
    }
  }

  function showFailure(error) {
    if (firstFrameRendered) {
      return;
    }
    console.error("[Mushukistan startup] Flutter startup failed", error);
    setStatus(text.failed);
    if (startupRoot) {
      startupRoot.classList.add("startup-failed");
    }
  }

  function isFlutterServiceWorker(worker) {
    if (!worker || !worker.scriptURL) {
      return false;
    }
    try {
      return new URL(worker.scriptURL, window.location.href).pathname.endsWith(
        "/flutter_service_worker.js"
      );
    } catch (_) {
      return false;
    }
  }

  async function retireLegacyFlutterServiceWorker() {
    if (!("serviceWorker" in navigator)) {
      return false;
    }

    try {
      var registrations = await navigator.serviceWorker.getRegistrations();
      var controlledByFlutter = isFlutterServiceWorker(
        navigator.serviceWorker.controller
      );
      var retired = false;

      for (var i = 0; i < registrations.length; i += 1) {
        var registration = registrations[i];
        var ownsFlutterWorker =
          isFlutterServiceWorker(registration.active) ||
          isFlutterServiceWorker(registration.waiting) ||
          isFlutterServiceWorker(registration.installing);
        if (ownsFlutterWorker) {
          retired = (await registration.unregister()) || retired;
        }
      }

      if (controlledByFlutter && retired) {
        logStage("legacy service worker retired; reloading once");
        window.location.reload();
        return true;
      }
    } catch (error) {
      console.warn(
        "[Mushukistan startup] Legacy service worker cleanup failed; continuing",
        error
      );
    }
    return false;
  }

  window.addEventListener(
    "flutter-first-frame",
    function () {
      firstFrameRendered = true;
      logStage("first Flutter frame");
      if (startupRoot) {
        startupRoot.remove();
        startupRoot = null;
        startupStatus = null;
      }
    },
    { once: true }
  );

  window.addEventListener("error", function (event) {
    if (!firstFrameRendered) {
      showFailure(event.error || event.message);
    }
  });

  window.addEventListener("unhandledrejection", function (event) {
    if (!firstFrameRendered) {
      showFailure(event.reason);
    }
  });

  async function startFlutter() {
    logStage("web bootstrap started");
    setStatus(text.preparing);
    if (await retireLegacyFlutterServiceWorker()) {
      return;
    }

    setStatus(text.loadingApp);
    await _flutter.loader.load({
      onEntrypointLoaded: async function (engineInitializer) {
        logStage("Dart entrypoint loaded");
        setStatus(text.starting);
        var appRunner = await engineInitializer.initializeEngine();
        logStage("Flutter engine initialized");
        await appRunner.runApp();
        logStage("Flutter application mounted");
      },
    });
  }

  startFlutter().catch(showFailure);
})();
