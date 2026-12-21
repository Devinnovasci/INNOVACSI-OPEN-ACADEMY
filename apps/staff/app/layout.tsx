import "@innovasci/ui/styles.css";
import type { Metadata } from "next";
import Link from "next/link";
import {
  createServerSupabase,
  getCurrentUser,
  getRolesInForce,
} from "@innovasci/auth/server";
import { signOut } from "./actions";

export const metadata: Metadata = {
  title: "ISOA Staff",
  description: "InnovaSci Open Academy staff panel",
};


export default async function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const client = createServerSupabase();
  const user = await getCurrentUser(client);
  const roles = user ? await getRolesInForce(client) : [];
  const primary = roles[0];

  // Navigation is data (J §8): the pages come from platform.nav_items, filtered by the roles in
  // force, so a new page is a seed change and never a role check in this file.
  const { data: navItems } = user
    ? await client.schema('platform').rpc('nav_for', { p_app: 'staff' })
    : { data: [] };
  const nav = ((navItems ?? []) as { label: string; route: string }[]).filter((item) =>
    item.route.startsWith('/'),
  );

  return (
    <html lang="en-GB">
      <body>
        <header className="top">
          <span className="brand">InnovaSci Open Academy · Staff</span>
          {user && (
            <nav>
              {nav.map((item) => (
                <Link key={item.route} href={item.route}>
                  {item.label}
                </Link>
              ))}
            </nav>
          )}
          {user ? (
            <form action={signOut} className="who">
              {primary ? (
                <span className="mono" title="Acting role">
                  Acting as {primary.role_type}
                </span>
              ) : null}{" "}
              <span>{user.email}</span>{" "}
              <button type="submit" className="quiet">
                Sign out
              </button>
            </form>
          ) : null}
        </header>
        <main>{children}</main>
      </body>
    </html>
  );
}
