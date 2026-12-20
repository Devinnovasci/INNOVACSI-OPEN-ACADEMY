import type { ReactNode } from 'react';

export function Card({ title, children, actions }: { title?: string; children: ReactNode; actions?: ReactNode }) {
  return (
    <section className="card">
      {(title || actions) && (
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: 14 }}>
          {title ? <h2 style={{ margin: 0 }}>{title}</h2> : <span />}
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
    </div>
  );
}

export function Badge({ children, tone }: { children: ReactNode; tone?: 'ok' | 'warn' | 'danger' }) {
  return <span className={tone ? `badge ${tone}` : 'badge'}>{children}</span>;
}

export function Notice({ kind, children }: { kind: 'ok' | 'error'; children: ReactNode }) {
  return <div className={`notice ${kind}`}>{children}</div>;
}

export function Field({
  label,
  name,
  type = 'text',
  required,
  defaultValue,
  placeholder,
  options,
  step,
  min,
  max,
}: {
  label: string;
  name: string;
  type?: string;
  required?: boolean;
  defaultValue?: string | number;
  placeholder?: string;
  options?: { value: string; label: string }[];
  step?: string;
  min?: string;
  max?: string;
}) {
  return (
    <label className="field">
      {label}
      {options ? (
        <select name={name} defaultValue={defaultValue as string | undefined} required={required}>
          {options.map((option) => (
            <option key={option.value} value={option.value}>
              {option.label}
            </option>
          ))}
        </select>
      ) : (
        <input
          name={name}
          type={type}
          required={required}
          defaultValue={defaultValue}
          placeholder={placeholder}
          step={step}
          min={min}
          max={max}
        />
      )}
    </label>
  );
}

export function SubmitButton({ children, quiet }: { children: ReactNode; quiet?: boolean }) {
  return (
    <button type="submit" className={quiet ? 'quiet' : undefined}>
      {children}
    </button>
  );
}
