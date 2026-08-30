"use client";

import Script from "next/script";
import { useCallback, useEffect, useRef, useState } from "react";

type TurnstileApi = {
  render: (
    container: HTMLElement,
    options: {
      action: string;
      language: string;
      sitekey: string;
      size: "flexible";
      theme: "light";
    },
  ) => string;
  remove: (widgetId: string) => void;
  reset: (widgetId: string) => void;
};

declare global {
  interface Window {
    turnstile?: TurnstileApi;
  }
}

export function ControlTurnstile({
  action,
  isPending,
  siteKey,
}: {
  action: string;
  isPending: boolean;
  siteKey: string;
}) {
  const container = useRef<HTMLDivElement>(null);
  const widgetId = useRef<string | null>(null);
  const wasPending = useRef(false);
  const [scriptReady, setScriptReady] = useState(false);

  const renderWidget = useCallback(() => {
    if (!container.current || !window.turnstile || widgetId.current) return;

    widgetId.current = window.turnstile.render(container.current, {
      action,
      language: "en",
      sitekey: siteKey,
      size: "flexible",
      theme: "light",
    });
  }, [action, siteKey]);

  useEffect(() => {
    if (scriptReady || window.turnstile) renderWidget();
  }, [renderWidget, scriptReady]);

  useEffect(() => {
    if (wasPending.current && !isPending && widgetId.current) {
      window.turnstile?.reset(widgetId.current);
    }
    wasPending.current = isPending;
  }, [isPending]);

  useEffect(
    () => () => {
      if (widgetId.current) window.turnstile?.remove(widgetId.current);
    },
    [],
  );

  return (
    <>
      <Script
        src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
        strategy="afterInteractive"
        onLoad={() => setScriptReady(true)}
      />
      <div className="cf-turnstile" ref={container} />
    </>
  );
}
