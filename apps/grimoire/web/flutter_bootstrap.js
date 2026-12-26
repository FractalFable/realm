// Like the file that Flutter makes when this one is missing, but emoji and other
// scripts come from this server (tool/fetch_fonts.sh), and never from Google, and
// offline_worker.js keeps the app on this device.
{{flutter_js}}
{{flutter_build_config}}
const config = {
  fontFallbackBaseUrl: 'fonts/',
  // The same for every browser, so that the worker knows which one to keep.
  canvasKitVariant: 'full',
};
_flutter.loader.load({
  config,
  onEntrypointLoaded: async (engine) => {
    const app = await engine.initializeEngine(config);
    await app.runApp();
    // Only now, so that it does not slow down the first start. A browser that
    // does not allow it just needs a connection.
    navigator.serviceWorker?.register('offline_worker.js').catch(() => {});
  },
});
