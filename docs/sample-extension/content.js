(() => {
  if (document.querySelector('[data-rustbrowser-demo]')) return;
  const banner = document.createElement('div');
  banner.dataset.rustbrowserDemo = '1';
  banner.textContent = 'RustBrowser content script is active';
  document.documentElement.appendChild(banner);
})();
