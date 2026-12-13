const CONSENT_KEY = 'cookie-consent';
const CONSENT_VERSION = 2;
const CONSENT_TTL_MS = 24 * 30 * 24 * 60 * 60 * 1000; // 24 months

export interface CookieConsent {
  version: number;
  timestamp: number;
  analytics: boolean;
  functional: boolean;
}

let sessionConsent: CookieConsent | null = null;

function loadConsent(): CookieConsent | null {
  try {
    const raw = localStorage.getItem(CONSENT_KEY);
    if (!raw) return sessionConsent;
    const parsed: CookieConsent = JSON.parse(raw);
    if (parsed.version !== CONSENT_VERSION) return null;
    if (Date.now() - parsed.timestamp > CONSENT_TTL_MS) return null;
    return parsed;
  } catch {
    return sessionConsent;
  }
}

export function saveConsent(analytics: boolean, functional: boolean): CookieConsent {
  const consent: CookieConsent = {
    version: CONSENT_VERSION,
    timestamp: Date.now(),
    analytics,
    functional,
  };
  sessionConsent = consent;
  try {
    localStorage.setItem(CONSENT_KEY, JSON.stringify(consent));
  } catch {
    // The preference still applies during this visit.
  }
  window.dispatchEvent(new CustomEvent('cookieConsentChange', { detail: consent }));
  return consent;
}

export function getConsent(): CookieConsent | null {
  if (typeof window === 'undefined') return null;
  return loadConsent();
}
