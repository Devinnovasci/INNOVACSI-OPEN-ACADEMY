import Link from 'next/link';

export default function NoAccess() {
  return (
    <div style={{ maxWidth: 520, margin: '80px auto' }}>
      <h1>No access</h1>
      <p className="lede">
        This account has no staff role in force, or it is suspended. Ask the Super Admin to check your role
        assignment. Every assignment carries a scope and, where the role is time-boxed, an end date.
      </p>
      <Link href="/sign-in">Back to sign-in</Link>
    </div>
  );
}
