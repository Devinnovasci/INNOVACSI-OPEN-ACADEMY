import type { ReactNode } from 'react';

export interface NavLink {
  label: string;
  route: string;
}

/** One shell for every app: skip link, seal header, navigation, main landmark, footer (J §4). */
export function AppShell({
  app,
  tagline,
  nav,
  children,
  footer,
  actingAs,
}: {
  app: string;
  tagline: string;
  nav: NavLink[];
  children: ReactNode;
  footer?: ReactNode;
  actingAs?: ReactNode;
}) {
  return (
    <div className="shell">
      <a className="skip-link" href="#main">
        Skip to main content
      </a>
      <header className="top">
        <a className="brand" href="/">
          <Seal />
          <span>
            InnovaSci Open Academy<span className="brand-app">{app}</span>
          </span>
        </a>
        {nav.length > 0 && (
          <nav aria-label="Primary">
            {nav.map((item) => (
              <a key={`${item.route}-${item.label}`} href={item.route}>
                {item.label}
              </a>
            ))}
          </nav>
        )}
        {actingAs}
      </header>
      <div className="aurora" role="presentation" />
      <main id="main" tabIndex={-1}>
        {children}
      </main>
      <footer className="foot">
        {footer}
        <p>{tagline}</p>
        <p className="mono">Powered by InnovaSci</p>
      </footer>
    </div>
  );
}

/** The seal is the logo everywhere (J §4). */
export function Seal({ size = 40 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 48 48" role="img" aria-label="InnovaSci Open Academy seal">
      <circle cx="24" cy="24" r="22" fill="none" stroke="currentColor" strokeWidth="2" />
      <circle cx="24" cy="24" r="16" fill="none" stroke="currentColor" strokeWidth="1" opacity="0.5" />
      <path d="M24 12l3.4 7.2 7.9.9-5.9 5.4 1.6 7.8L24 29.6l-6.9 3.7 1.6-7.8-5.9-5.4 7.9-.9z" fill="currentColor" />
    </svg>
  );
}

export function PageHeader({ title, lede, actions }: { title: string; lede?: string; actions?: ReactNode }) {
  return (
    <div className="page-head">
      <div>
        <h1>{title}</h1>
        {lede ? <p className="lede">{lede}</p> : null}
      </div>
      {actions}
    </div>
  );
}

export function Card({ title, children, actions }: { title?: string; children: ReactNode; actions?: ReactNode }) {
  return (
    <section className="card" aria-label={title}>
      {(title || actions) && (
        <div className="card-head">
          {title ? <h2>{title}</h2> : <span />}
          {actions}
        </div>
      )}
      {children}
    </section>
  );
}

export function Stat({ label, value, alert }: { label: string; value: ReactNode; alert?: boolean }) {
  return (
    <div className={alert ? 'stat alert' : 'stat'}>
      <div className="label">{label}</div>
      <div className="value">{value}</div>
      {alert ? <span className="sr-only">Needs attention</span> : null}
    </div>
  );
}

export type Tone = 'ok' | 'warn' | 'danger' | 'info';

/** Status is never colour alone: an icon and a word always travel with it (J §4). */
export function StatusChip({ status, tone = 'info' }: { status: string; tone?: Tone }) {
  const icon = tone === 'ok' ? '✓' : tone === 'warn' ? '!' : tone === 'danger' ? '×' : '•';
  return (
    <span className={`chip ${tone}`}>
      <span aria-hidden="true">{icon}</span> {status}
    </span>
  );
}

export function Badge({ children, tone }: { children: ReactNode; tone?: Tone }) {
  return <span className={tone ? `badge ${tone}` : 'badge'}>{children}</span>;
}

export function Notice({ kind, children }: { kind: 'ok' | 'error' | 'info'; children: ReactNode }) {
  return (
    <div className={`notice ${kind}`} role={kind === 'error' ? 'alert' : 'status'}>
      {children}
    </div>
  );
}

export function EmptyState({ title, children }: { title: string; children?: ReactNode }) {
  return (
    <div className="empty">
      <p className="strong">{title}</p>
      {children}
    </div>
  );
}

export function ErrorState({ title, retry }: { title: string; retry?: string }) {
  return (
    <div className="notice error" role="alert">
      <p className="strong">{title}</p>
      {retry ? (
        <a className="button" href={retry}>
          Try again
        </a>
      ) : null}
    </div>
  );
}

export function Table({ head, children }: { head: string[]; children: ReactNode }) {
  return (
    <div className="table-wrap">
      <table>
        <thead>
          <tr>
            {head.map((cell) => (
              <th key={cell} scope="col">
                {cell}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>{children}</tbody>
      </table>
    </div>
  );
}

export function Field({
  label,
  name,
  type = 'text',
  required,
  defaultValue,
  placeholder,
  hint,
  options,
  step,
  min,
  max,
  accept,
}: {
  label: string;
  name: string;
  type?: string;
  required?: boolean;
  defaultValue?: string | number;
  placeholder?: string;
  hint?: string;
  options?: { value: string; label: string }[];
  step?: string;
  min?: string;
  max?: string;
  accept?: string;
}) {
  const id = `field-${name}`;
  const describedBy = hint ? `${id}-hint` : undefined;
  return (
    <div className="field">
      <label htmlFor={id}>
        {label}
        {required ? <span className="req"> (required)</span> : null}
      </label>
      {options ? (
        <select id={id} name={name} required={required} defaultValue={defaultValue} aria-describedby={describedBy}>
          {options.map((option) => (
            <option key={option.value} value={option.value}>
              {option.label}
            </option>
          ))}
        </select>
      ) : type === 'textarea' ? (
        <textarea id={id} name={name} required={required} placeholder={placeholder} aria-describedby={describedBy} />
      ) : (
        <input
          id={id}
          name={name}
          type={type}
          required={required}
          defaultValue={defaultValue}
          placeholder={placeholder}
          step={step}
          min={min}
          max={max}
          accept={accept}
          aria-describedby={describedBy}
        />
      )}
      {hint ? (
        <p className="hint" id={`${id}-hint`}>
          {hint}
        </p>
      ) : null}
    </div>
  );
}

export function Steps({ current, steps }: { current: number; steps: string[] }) {
  return (
    <ol className="steps" aria-label="Progress">
      {steps.map((step, index) => (
        <li key={step} aria-current={index + 1 === current ? 'step' : undefined}>
          <span className="num" aria-hidden="true">
            {index + 1}
          </span>
          {step}
        </li>
      ))}
    </ol>
  );
}
