'use client';

/**
 * In-app notice banner (Addendum 1).
 *
 * A labelled, non-modal region above the page header. It is the only place a
 * service notice is displayed: no modal, no overlay, no toast and no push.
 * The strip reads the static feed first, falls back to the signed-in API, keeps
 * the last good copy and derives the phase locally from the times.
 */

import React from 'react';
import { colours, spacing } from '../../tokens';
import {
  DEFAULT_OFFLINE_MESSAGE,
  NoticeFeed,
  NoticeItem,
  NoticePhase,
  NoticePortal,
  derivePhase,
  formatLocal,
  formatUtc,
  isDismissiblePhase,
  isLive,
  matchesComponent,
  matchesPortal,
  mergeNotices,
  normaliseFeed,
  noticeKey,
  orderNotices,
  verifyFeed,
} from './noticeUtils';

export interface NoticeStripProps {
  portal: NoticePortal;
  component?: string | null;
  feedUrl?: string;
  apiUrl?: string;
  apiKey?: string;
  signedIn?: boolean;
  compact?: boolean;
  initialNotices?: NoticeItem[];
  pollSeconds?: number;
  className?: string;
  now?: Date;
  onDismiss?: (notice: NoticeItem) => void | Promise<void>;
}

const CACHE_KEY = 'innovasci.notice.cache.v1';
const SESSION_DISMISS_KEY = 'innovasci.notice.dismissed.v1';
const LOCAL_DISMISS_KEY = 'innovasci.notice.dismissed.local.v1';

const TONE: Record<string, { background: string; icon: string; iconColor: string }> = {
  planned_maintenance: { background: colours.purple, icon: 'calendar', iconColor: colours.white },
  disruption: { background: colours.darkNavy, icon: 'alert', iconColor: colours.white },
  service_change: { background: colours.deepBlue, icon: 'info', iconColor: colours.white },
  resolved: { background: colours.darkNavy, icon: 'check', iconColor: colours.cyan },
};

function Icon({ name, size = 18 }: { name: string; size?: number }) {
  const common = {
    width: size,
    height: size,
    viewBox: '0 0 24 24',
    fill: 'none',
    stroke: 'currentColor',
    strokeWidth: 2,
    strokeLinecap: 'round' as const,
    strokeLinejoin: 'round' as const,
    'aria-hidden': true,
    focusable: false,
  };
  if (name === 'alert') {
    return (
      <svg {...common}>
        <path d="M12 3 2 21h20L12 3Z" />
        <path d="M12 9v5" />
        <path d="M12 17h.01" />
      </svg>
    );
  }
  if (name === 'check') {
    return (
      <svg {...common}>
        <path d="m4 12 5 5L20 6" />
      </svg>
    );
  }
  if (name === 'wrench') {
    return (
      <svg {...common}>
        <path d="M14.7 6.3a4 4 0 0 0-5.4 5.4L3 18v3h3l6.3-6.3a4 4 0 0 0 5.4-5.4l-2.1 2.1-2.1-2.1 2.2-2Z" />
      </svg>
    );
  }
  if (name === 'calendar') {
    return (
      <svg {...common}>
        <rect x="3" y="5" width="18" height="16" rx="2" />
        <path d="M8 3v4M16 3v4M3 11h18" />
      </svg>
    );
  }
  return (
    <svg {...common}>
      <circle cx="12" cy="12" r="9" />
      <path d="M12 11v5M12 8h.01" />
    </svg>
  );
}

function toneFor(notice: NoticeItem, phase: NoticePhase) {
  if (phase === 'resolved' || phase === 'finished') return TONE.resolved;
  const base = TONE[notice.kind] ?? TONE.service_change;
  if (notice.kind === 'planned_maintenance' && phase === 'in_progress') {
    return { ...base, icon: 'wrench' };
  }
  return base;
}

function readStorage(key: string, session: boolean): string[] {
  if (typeof window === 'undefined') return [];
  try {
    const raw = (session ? window.sessionStorage : window.localStorage).getItem(key);
    const parsed = raw ? JSON.parse(raw) : [];
    return Array.isArray(parsed) ? parsed.filter(v => typeof v === 'string') : [];
  } catch {
    return [];
  }
}

function writeStorage(key: string, values: string[], session: boolean): void {
  if (typeof window === 'undefined') return;
  try {
    (session ? window.sessionStorage : window.localStorage).setItem(key, JSON.stringify(values));
  } catch {
    /* storage can be unavailable; the dismissal then lasts for this render */
  }
}

export function NoticeStrip({
  portal,
  component = null,
  feedUrl,
  apiUrl,
  apiKey,
  signedIn = false,
  compact = false,
  initialNotices,
  pollSeconds,
  className,
  now,
  onDismiss,
}: NoticeStripProps) {
  const [notices, setNotices] = React.useState<NoticeItem[]>(initialNotices ?? []);
  const [lastChecked, setLastChecked] = React.useState<Date | null>(null);
  const [offline, setOffline] = React.useState(false);
  const [dataSaver, setDataSaver] = React.useState(false);
  const [dismissed, setDismissed] = React.useState<string[]>([]);
  const [expanded, setExpanded] = React.useState(false);
  const [showAll, setShowAll] = React.useState(false);
  const etagRef = React.useRef<string | null>(null);
  const feedRef = React.useRef<NoticeFeed | null>(null);
  const noticesRef = React.useRef<NoticeItem[]>(initialNotices ?? []);
  React.useEffect(() => {
    noticesRef.current = notices;
  }, [notices]);

  const supabaseBase =
    typeof process !== 'undefined'
      ? process.env.NEXT_PUBLIC_SUPABASE_URL?.replace(/\/$/, '')
      : undefined;
  const resolvedFeedUrl =
    feedUrl ??
    (typeof process !== 'undefined' ? process.env.NEXT_PUBLIC_NOTICE_FEED_URL : undefined) ??
    (supabaseBase ? `${supabaseBase}/rest/v1/public_notice_feed?select=feed` : undefined);
  const resolvedApiUrl = apiUrl ?? supabaseBase;
  const resolvedApiKey =
    apiKey ??
    (typeof process !== 'undefined' ? process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY : undefined);

  React.useEffect(() => {
    setDismissed(readStorage(signedIn ? LOCAL_DISMISS_KEY : SESSION_DISMISS_KEY, !signedIn));
    if (typeof window === 'undefined') return;
    try {
      const raw = window.localStorage.getItem(CACHE_KEY);
      if (!raw) return;
      const cached = JSON.parse(raw) as { notices?: NoticeItem[]; checked_at?: string };
      if (Array.isArray(cached.notices) && cached.notices.length > 0) {
        setNotices(current => (current.length > 0 ? current : (cached.notices ?? [])));
        if (cached.checked_at) setLastChecked(new Date(cached.checked_at));
      }
    } catch {
      /* a corrupt cache is ignored */
    }
  }, [signedIn]);

  React.useEffect(() => {
    if (typeof window === 'undefined') return;
    let cancelled = false;
    const connection = (navigator as Navigator & { connection?: { saveData?: boolean } })
      .connection;
    const saveData = Boolean(connection?.saveData);
    setDataSaver(saveData);

    const load = async () => {
      if (cancelled) return;
      if (!navigator.onLine) {
        setOffline(true);
        return;
      }
      let gotSomething = false;
      if (resolvedFeedUrl) {
        try {
          const headers: Record<string, string> = { Accept: 'application/json' };
          if (resolvedApiKey) {
            headers.apikey = resolvedApiKey;
            headers.Authorization = `Bearer ${resolvedApiKey}`;
          }
          if (etagRef.current) headers['If-None-Match'] = etagRef.current;
          const response = await fetch(resolvedFeedUrl, { headers, cache: 'no-store' });
          if (response.status === 304) {
            gotSomething = true;
          } else if (response.ok) {
            const feed = normaliseFeed(await response.json());
            if (!feed || !(await verifyFeed(feed))) {
              throw new Error('notice feed checksum mismatch');
            }
            feedRef.current = feed;
            etagRef.current = response.headers.get('ETag');
            if (!cancelled) {
              setNotices(current => mergeNotices(feed.notices ?? [], current));
              setLastChecked(new Date());
              setOffline(false);
              try {
                window.localStorage.setItem(
                  CACHE_KEY,
                  JSON.stringify({
                    notices: feed.notices ?? [],
                    checked_at: new Date().toISOString(),
                  })
                );
              } catch {
                /* ignore quota errors */
              }
            }
            gotSomething = true;
          }
        } catch {
          /* fall through to the signed-in API and the cache */
        }
      }

      if (resolvedApiUrl && signedIn) {
        try {
          const response = await fetch(
            `${resolvedApiUrl.replace(/\/$/, '')}/rest/v1/rpc/my_notices`,
            {
              method: 'POST',
              headers: {
                'Content-Type': 'application/json',
                ...(resolvedApiKey
                  ? { apikey: resolvedApiKey, Authorization: `Bearer ${resolvedApiKey}` }
                  : {}),
              },
              body: JSON.stringify({ p_portal: portal, p_component: component }),
              cache: 'no-store',
            }
          );
          if (response.ok) {
            const mine = (await response.json()) as NoticeItem[];
            if (!cancelled && Array.isArray(mine)) {
              setNotices(current => mergeNotices(mine, current));
              setLastChecked(new Date());
              setOffline(false);
            }
            gotSomething = true;
          }
        } catch {
          /* the cache or the fixed message takes over */
        }
      }

      if (!gotSomething && !cancelled && noticesRef.current.length === 0) {
        setOffline(true);
      }
    };

    void load();
    const seconds = Math.min(300, Math.max(30, pollSeconds ?? feedRef.current?.ttl_seconds ?? 60));
    const timer = saveData ? null : window.setInterval(load, seconds * 1000);
    const onOnline = () => {
      setOffline(false);
      void load();
    };
    const onOffline = () => setOffline(true);
    window.addEventListener('online', onOnline);
    window.addEventListener('offline', onOffline);

    return () => {
      cancelled = true;
      if (timer !== null) window.clearInterval(timer);
      window.removeEventListener('online', onOnline);
      window.removeEventListener('offline', onOffline);
    };
  }, [resolvedFeedUrl, resolvedApiUrl, resolvedApiKey, portal, component, signedIn, pollSeconds]);

  const handleDismiss = async (notice: NoticeItem) => {
    const key = noticeKey(notice);
    const next = [...dismissed, key];
    setDismissed(next);
    writeStorage(signedIn ? LOCAL_DISMISS_KEY : SESSION_DISMISS_KEY, next, !signedIn);
    if (onDismiss) {
      try {
        await onDismiss(notice);
      } catch {
        /* the local dismissal still holds */
      }
    }
  };

  const clock = now ?? new Date();
  const visible = orderNotices(
    notices.filter(notice => {
      if (!isLive(notice, clock)) return false;
      if (!matchesPortal(notice, portal)) return false;
      if (!matchesComponent(notice, component)) return false;
      const phase = derivePhase(notice, clock);
      if (isDismissiblePhase(phase) && dismissed.includes(noticeKey(notice))) return false;
      return true;
    }),
    clock
  );

  if (visible.length === 0 && !offline) return null;

  if (visible.length === 0 && offline) {
    return (
      <section
        aria-label="Service notices"
        aria-live="polite"
        className={['notice-strip', className].filter(Boolean).join(' ')}
        style={{
          background: colours.darkNavy,
          color: colours.white,
          padding: compact ? `${spacing[2]} ${spacing[4]}` : `${spacing[3]} ${spacing[4]}`,
          fontFamily: 'Inter, system-ui, sans-serif',
        }}
      >
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            gap: spacing[2],
            maxWidth: '1200px',
            margin: '0 auto',
          }}
        >
          <Icon name="info" />
          <span style={{ fontSize: compact ? '0.8125rem' : '0.875rem' }}>
            {DEFAULT_OFFLINE_MESSAGE}
          </span>
        </div>
      </section>
    );
  }

  const primary = visible[0];
  const primaryPhase = derivePhase(primary, clock);
  const tone = toneFor(primary, primaryPhase);
  const local = formatLocal(primary.starts_at);
  const others = visible.slice(1);
  const assertive =
    primary.kind === 'disruption' && (primaryPhase === 'open' || primaryPhase === 'update');

  const buttonStyle: React.CSSProperties = {
    background: 'transparent',
    border: 'none',
    color: colours.white,
    font: 'inherit',
    fontSize: '0.8125rem',
    textDecoration: 'underline',
    cursor: 'pointer',
    padding: 0,
  };

  const renderItem = (notice: NoticeItem, index: number) => {
    const phase = derivePhase(notice, clock);
    const itemTone = toneFor(notice, phase);
    const itemLocal = formatLocal(notice.starts_at);
    return (
      <div
        key={notice.id}
        style={{
          display: 'flex',
          flexWrap: 'wrap',
          alignItems: 'center',
          gap: spacing[2],
          maxWidth: '1200px',
          margin: '0 auto',
          paddingTop: index === 0 ? 0 : spacing[2],
          borderTop: index === 0 ? 'none' : '1px solid rgba(255,255,255,0.28)',
          marginTop: index === 0 ? 0 : spacing[2],
        }}
      >
        <span style={{ display: 'inline-flex', color: itemTone.iconColor }} aria-hidden="true">
          <Icon name={itemTone.icon} size={compact ? 16 : 18} />
        </span>
        <strong
          style={{ fontSize: '0.8125rem', letterSpacing: '0.02em', textTransform: 'uppercase' }}
        >
          {notice.label}
        </strong>
        <span style={{ fontSize: compact ? '0.8125rem' : '0.9375rem', flex: '1 1 240px' }}>
          {notice.strip_text}
        </span>
        <span style={{ fontSize: '0.8125rem', opacity: 0.95 }}>
          {itemLocal.text} · {itemLocal.wat}
        </span>
        {notice.external && notice.external_service_note ? (
          <span style={{ fontSize: '0.8125rem', flexBasis: '100%', opacity: 0.95 }}>
            {notice.external_service_note}
          </span>
        ) : null}
      </div>
    );
  };

  return (
    <section
      aria-label="Service notices"
      aria-live={assertive ? 'assertive' : 'polite'}
      className={['notice-strip', className].filter(Boolean).join(' ')}
      style={{
        background: tone.background,
        color: colours.white,
        fontFamily: 'Inter, system-ui, sans-serif',
        padding: compact ? `${spacing[2]} ${spacing[4]}` : `${spacing[3]} ${spacing[4]}`,
        minHeight: compact ? 36 : 44,
        boxSizing: 'border-box',
      }}
    >
      <div
        style={{
          display: 'flex',
          flexWrap: 'wrap',
          alignItems: 'center',
          gap: spacing[2],
          maxWidth: '1200px',
          margin: '0 auto',
        }}
      >
        <span style={{ display: 'inline-flex', color: tone.iconColor }} aria-hidden="true">
          <Icon name={tone.icon} size={compact ? 16 : 18} />
        </span>
        <strong
          style={{ fontSize: '0.8125rem', letterSpacing: '0.02em', textTransform: 'uppercase' }}
        >
          {primary.label}
        </strong>
        <span style={{ fontSize: compact ? '0.8125rem' : '0.9375rem', flex: '1 1 240px' }}>
          {primary.strip_text}
        </span>
        <span style={{ fontSize: '0.8125rem', opacity: 0.95 }}>
          {local.text} · {local.wat}
          {(offline || dataSaver) && lastChecked
            ? ` · Last updated ${lastChecked.toLocaleTimeString()}`
            : ''}
        </span>

        {primary.detail_text || primary.external_service_note || primary.resolved_text ? (
          <button
            type="button"
            style={buttonStyle}
            aria-expanded={expanded}
            onClick={() => setExpanded(value => !value)}
          >
            {expanded ? 'Hide details' : 'Details'}
          </button>
        ) : null}

        {others.length > 0 ? (
          <button
            type="button"
            style={buttonStyle}
            aria-expanded={showAll}
            onClick={() => setShowAll(value => !value)}
          >
            {showAll
              ? 'Show fewer notices'
              : `${others.length} more notice${others.length === 1 ? '' : 's'}`}
          </button>
        ) : null}

        {primary.dismissible !== false && isDismissiblePhase(primaryPhase) ? (
          <button
            type="button"
            style={{ ...buttonStyle, textDecoration: 'none', fontSize: '1.125rem', lineHeight: 1 }}
            aria-label="Dismiss this notice"
            onClick={() => void handleDismiss(primary)}
          >
            ×
          </button>
        ) : null}
      </div>

      {expanded ? (
        <div
          style={{
            maxWidth: '1200px',
            margin: `${spacing[2]} auto 0`,
            paddingTop: spacing[2],
            borderTop: '1px solid rgba(255,255,255,0.28)',
            fontSize: '0.875rem',
            lineHeight: 1.5,
          }}
        >
          {primary.detail_text ? (
            <p style={{ margin: `0 0 ${spacing[2]} 0` }}>{primary.detail_text}</p>
          ) : null}
          {primary.external_service_note ? (
            <p style={{ margin: `0 0 ${spacing[2]} 0` }}>{primary.external_service_note}</p>
          ) : null}
          {primary.resolved_text ? (
            <p style={{ margin: `0 0 ${spacing[2]} 0` }}>{primary.resolved_text}</p>
          ) : null}
          {primary.next_update_at ? (
            <p style={{ margin: `0 0 ${spacing[2]} 0` }}>
              Next update: {formatLocal(primary.next_update_at).text}
            </p>
          ) : null}
          <p style={{ margin: 0 }}>
            Starts {formatUtc(primary.starts_at)} UTC
            {primary.ends_at ? `, ends ${formatUtc(primary.ends_at)} UTC` : ''}
            {lastChecked ? `. Last checked ${lastChecked.toLocaleTimeString()}` : ''}
          </p>
        </div>
      ) : null}

      {showAll && others.length > 0 ? (
        <div style={{ maxWidth: '1200px', margin: `${spacing[2]} auto 0` }}>
          {others.map((notice, index) => renderItem(notice, index))}
        </div>
      ) : null}
    </section>
  );
}

export default NoticeStrip;
