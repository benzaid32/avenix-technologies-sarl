export default function AccessDeniedPage() {
  return (
    <main className="centered-state">
      <div>
        <p className="eyebrow">Access denied</p>
        <h1>This account is not the platform owner</h1>
        <p>An active platform role and TOTP verification are required.</p>
        <form action="/auth/sign-out" method="post">
          <button className="secondary-button" type="submit">
            Sign out
          </button>
        </form>
      </div>
    </main>
  );
}
