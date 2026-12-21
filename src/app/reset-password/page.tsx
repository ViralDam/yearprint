import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { AuthCard } from "@/components/auth/auth-card";
import { ResetPasswordForm } from "@/components/auth/forms";

export const metadata: Metadata = {
  title: "Set a new password",
  robots: { index: false },
  // The address holds a one-time token: don't pass it on to other sites.
  referrer: "no-referrer",
};

/** Where the link in the password email lands, with `?token=` (or `?error=`). */
export default function ResetPasswordPage({ searchParams }: PageProps<"/reset-password">) {
  return (
    <Suspense
      fallback={
        <AuthCard title="Set a new password" subtitle="Checking your link…">
          {null}
        </AuthCard>
      }
    >
      <Reset searchParams={searchParams} />
    </Suspense>
  );
}

async function Reset({ searchParams }: Pick<PageProps<"/reset-password">, "searchParams">) {
  const { token } = await searchParams;
  if (typeof token !== "string" || !token) {
    return (
      <AuthCard
        title="This link has run out"
        subtitle="Links to set a password work once, for an hour. Ask for a new one and we'll send it straight away."
      >
        <Link href="/forgot-password" className="btn-accent block text-center">
          Send a new link
        </Link>
      </AuthCard>
    );
  }
  return (
    <AuthCard title="Set a new password" subtitle="Choose a new password for your account.">
      <ResetPasswordForm token={token} />
    </AuthCard>
  );
}
