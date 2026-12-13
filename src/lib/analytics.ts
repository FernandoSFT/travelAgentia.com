import { getConsent } from './cookieConsent';

export function track(eventName: string, props?: Record<string, unknown>) {
  if (typeof window === 'undefined' || !getConsent()?.analytics || navigator.doNotTrack === '1') return;
  window.plausible?.(eventName, { props });
}

export function startAnalytics(domain?: string) {
  if (!domain || navigator.doNotTrack === '1') return;
  let script: HTMLScriptElement | undefined;
  let pageviewSent = false;

  function sendPageview() {
    if (pageviewSent || !getConsent()?.analytics || !window.plausible) return;
    track('pageview');
    pageviewSent = true;
  }

  function sync() {
    if (!getConsent()?.analytics) return;

    if (!script) {
      script = document.createElement('script');
      script.dataset.domain = domain;
      script.src = 'https://plausible.io/js/script.manual.js';
      script.addEventListener('load', sendPageview, { once: true });
      document.head.append(script);
      return;
    }

    sendPageview();
  }

  window.addEventListener('cookieConsentChange', sync);
  sync();
}

declare global {
  interface Window {
    plausible?: (eventName: string, options?: { props?: Record<string, unknown> }) => void;
  }
}
