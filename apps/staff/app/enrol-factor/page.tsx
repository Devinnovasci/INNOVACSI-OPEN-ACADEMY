'use client';

import { useState } from 'react';
import { useRouter } from 'next/navigation';
import { createBrowserSupabase } from '@innovasci/auth/client';
import { challengeAndVerify, enrolTotp } from '@innovasci/auth/factors';

export default function EnrolFactor() {
  const router = useRouter();
  const [factorId, setFactorId] = useState<string | null>(null);
  const [qr, setQr] = useState<string | null>(null);
  const [secret, setSecret] = useState<string | null>(null);
  const [code, setCode] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function start() {
    setBusy(true);
    setError(null);
    try {
      const data = await enrolTotp(createBrowserSupabase(), 'ISOA staff');
      setFactorId(data.id);
      setQr(data.totp.qr_code);
      setSecret(data.totp.secret);
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  }

  async function verify(event: React.FormEvent) {
    event.preventDefault();
    if (!factorId) return;
    setBusy(true);
    setError(null);
    try {
      await challengeAndVerify(createBrowserSupabase(), factorId, code);
      router.push('/');
      router.refresh();
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div style={{ maxWidth: 520, margin: '60px auto' }}>
      <h1>Enrol a second factor</h1>
      <p className="lede">
        Your account stays invited until a verified factor exists. The database refuses to activate a staff
        account without one (D18).
      </p>
      {error ? <div className="notice error">{error}</div> : null}

      {!qr ? (
        <div className="card">
          <button type="button" onClick={start} disabled={busy}>
            {busy ? 'Preparing…' : 'Start enrolment'}
          </button>
        </div>
      ) : (
        <form onSubmit={verify} className="card" style={{ display: 'grid', gap: 14 }}>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={qr} alt="Authenticator QR code" width={180} height={180} />
          <p className="small muted">
            Scan the code, or enter this secret by hand: <span className="mono">{secret}</span>
          </p>
          <label className="field">
            Six-digit code
            <input
              inputMode="numeric"
              pattern="[0-9]{6}"
              value={code}
              onChange={(e) => setCode(e.target.value)}
              required
            />
          </label>
          <button type="submit" disabled={busy}>
            {busy ? 'Checking…' : 'Verify and activate'}
          </button>
        </form>
      )}
    </div>
  );
}
