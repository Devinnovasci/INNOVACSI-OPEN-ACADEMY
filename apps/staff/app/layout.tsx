import "./globals.css";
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

const NAV = [
  { href: "/", label: "Overview" },
  { href: "/accounts", label: "Accounts" },
  { href: "/governance", label: "Governance" },
  { href: "/backups", label: "Backups and cover" },
  { href: "/programmes", label: "Programmes" },
  { href: "/admissions", label: "Admissions" },
  { href: "/intakes", label: "Intakes and runs" },
  { href: "/run-list", label: "Run list" },
  { href: "/courses", label: "Courses" },
  { href: "/commissions", label: "Build commissions" },
  { href: "/pool", label: "The pool" },
  { href: "/staffing", label: "Staffing" },
  { href: "/delivery", label: "Live delivery" },
  { href: "/community", label: "Community" },
  { href: "/capacity", label: "Capacity" },
  { href: "/recovery", label: "Student recovery" },
  { href: "/settings", label: "Settings" },
  { href: "/audit", label: "Audit" },
];

export default async function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const client = createServerSupabase();
  const user = await getCurrentUser(client);
  const roles = user ? await getRolesInForce(client) : [];
  const primary = roles[0];

  return (
    <html lang="en-GB">
      <body>
        <header className="top">
          <span className="brand">InnovaSci Open Academy · Staff</span>
          {user && (
            <nav>
              {NAV.map((item) => (
                <Link key={item.href} href={item.href}>
                  {item.label}
                </Link>
              ))}
            </nav>
          )}
          {user ? (
            <form action={signOut} className="who">
              {primary ? (
                <span className="mono">{primary.role_type}</span>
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
