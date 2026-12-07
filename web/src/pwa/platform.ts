/** Browsers on iOS that aren't Safari (only Safari offers Add to Home Screen this way). */
const OTHER_IOS_BROWSERS = /CriOS|FxiOS|EdgiOS|OPiOS|GSA\/|DuckDuckGo|YaBrowser/;

/** Safari on an iPhone or iPad. iPadOS Safari reports a Mac user agent, so a "Macintosh"
 *  with a touch screen counts as an iPad. */
export function isIosSafari(userAgent: string, maxTouchPoints: number): boolean {
  const ios =
    /iP(hone|od|ad)/.test(userAgent) || (/Macintosh/.test(userAgent) && maxTouchPoints > 1);
  return ios && /Safari\//.test(userAgent) && !OTHER_IOS_BROWSERS.test(userAgent);
}

/** Opened from the Home Screen (iOS) or as an installed app (everywhere else). */
export function isStandalone(): boolean {
  const iosStandalone = (navigator as Navigator & { standalone?: boolean }).standalone === true;
  return iosStandalone || window.matchMedia?.("(display-mode: standalone)").matches === true;
}
