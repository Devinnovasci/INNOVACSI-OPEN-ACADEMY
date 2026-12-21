import { Card, Field, Notice, PageHeader } from '@innovasci/ui';
import { signIn } from '../actions';

export default function SignIn({ searchParams }: { searchParams: { error?: string } }) {
  return (
    <>
      <PageHeader title="Sign in" lede="Your account opens after a second step. Sponsors and employers sign in with an email address and a one-time code." />
      {searchParams.error ? <Notice kind="error">{searchParams.error}</Notice> : null}
      <Card title="Student and alumni sign-in">
        <form action={signIn}>
          <Field label="Email address" name="email" type="email" required />
          <Field label="Password" name="password" type="password" required />
          <button type="submit">Sign in</button>
        </form>
      </Card>
    </>
  );
}
