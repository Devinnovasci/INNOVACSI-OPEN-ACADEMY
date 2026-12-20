'use client';

import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { createBrowserSupabase } from '@innovasci/auth/client';
import { challengeAndVerify, listFactors, type FactorSummary } from '@innovasci/auth/factors';

export default function SecondFactor() {
  const router = useRouter();
  const [factors, setFactors] = useState<FactorSummary[]>([]);
  const [code, setCode] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    const client = createBrowserSupabase();
    listFactors(client)
      .then((all) => setFactors(all.filter((factor) => factor.status === 'verified')))
      .catch((e: Error) => setError(e.message));
  }, []);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    const factor = factors[0];
    if (!factor) return;
    setBusy(true);
    setError(null);
    try {
      await challengeAndVerify(createBrowserSupabase(), factor.id, code);
      router.push('/');
      router.refresh();
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div style={{ maxWidth: 420, margin: '60px auto' }}>
      <h1>Second factor</h1>
      <p className="lede">Enter the six-digit code from your authenticator app.</p>
      {error ? <div className="notice error">{error}</div> : null}
      <form onSubmit={submit} className="card" style={{ display: 'grid', gap: 14 }}>
        <label className="field">
          Code
          <input
            name="code"
            inputMode="numeric"
            autoComplete="one-time-code"
            pattern="[0-9]{6}"
            value={code}
            onChange={(e) => setCode(e.target.value)}
            required
          />
        </label>
        <button type="submit" disabled={busy || factors.length === 0}>
          {busy ? 'Checking…' : 'Verify'}
        </button>
        {factors.length === 0 ? <p className="small muted">No verified factor found for this account.</p> : null}
      </form>
    </div>
  );
}
