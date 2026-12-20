import { signIn } from '../actions';
import { Notice } from '@/components/ui';

export const dynamic = 'force-dynamic';

export default function SignIn({ searchParams }: { searchParams: { error?: string } }) {
  return (
    <div style={{ maxWidth: 420, margin: '60px auto' }}>
      <h1>Staff sign-in</h1>
      <p className="lede">Every staff account needs a second factor before it becomes active (D18).</p>

      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}

      <form action={signIn} className="card" style={{ display: 'grid', gap: 14 }}>
        <label className="field">
          Email
          <input name="email" type="email" required autoComplete="username" />
        </label>
        <label className="field">
          Password
          <input name="password" type="password" required autoComplete="current-password" />
        </label>
        <button type="submit">Continue</button>
      </form>
    </div>
  );
}
