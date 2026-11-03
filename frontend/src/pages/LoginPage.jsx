import { Building2, Eye, EyeOff, LogIn } from "lucide-react";
import { useState } from "react";
import { Navigate, useNavigate } from "react-router-dom";
import { useAuth } from "../hooks/useAuth";

const demoUsers = [
  ["Сотрудник", "employee@vlk-oil.ru", "employee123"],
  ["Кадры", "hr@vlk-oil.ru", "hr123"],
  ["Руководитель", "manager@vlk-oil.ru", "manager123"],
  ["Администратор", "admin@vlk-oil.ru", "admin123"],
];

export default function LoginPage() {
  const { login, isAuthenticated } = useAuth();
  const navigate = useNavigate();
  const [email, setEmail] = useState("employee@vlk-oil.ru");
  const [password, setPassword] = useState("employee123");
  const [showPassword, setShowPassword] = useState(false);
  const [showDemoUsers, setShowDemoUsers] = useState(false);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  if (isAuthenticated) return <Navigate to="/" replace />;

  async function handleSubmit(event) {
    event.preventDefault();
    setLoading(true);
    setError("");
    try {
      await login(email, password);
      navigate("/");
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="login-page">
      <section className="login-panel">
        <div className="login-brand">
          <div className="login-logo">
            <Building2 size={28} />
          </div>
          <div>
            <h1>ВЛК-ОЙЛ</h1>
            <p>Кадровый документооборот</p>
          </div>
        </div>

        <form className="form login-form" onSubmit={handleSubmit}>
          <label>
            Email
            <input value={email} onChange={(event) => setEmail(event.target.value)} type="email" required />
          </label>
          <label>
            Пароль
            <div className="password-field">
              <input
                value={password}
                onChange={(event) => setPassword(event.target.value)}
                type={showPassword ? "text" : "password"}
                required
              />
              <button
                type="button"
                className="password-toggle"
                onClick={() => setShowPassword((value) => !value)}
                aria-label={showPassword ? "Скрыть пароль" : "Показать пароль"}
                title={showPassword ? "Скрыть пароль" : "Показать пароль"}
              >
                {showPassword ? <EyeOff size={18} /> : <Eye size={18} />}
              </button>
            </div>
          </label>

          {error && <div className="alert error">{error}</div>}

          <div className="login-actions">
            <button className="primary-button" disabled={loading}>
              <LogIn size={18} />
              {loading ? "Вход..." : "Войти"}
            </button>
            <button
              className="demo-toggle-dot"
              type="button"
              onClick={() => setShowDemoUsers((value) => !value)}
              aria-label="Показать демо-пользователей"
              title="Демо-пользователи"
            />
          </div>
        </form>

        {showDemoUsers && (
          <div className="demo-grid">
            {demoUsers.map(([label, demoEmail, demoPassword]) => (
              <button
                key={demoEmail}
                className="demo-button"
                type="button"
                onClick={() => {
                  setEmail(demoEmail);
                  setPassword(demoPassword);
                }}
              >
                {label}
              </button>
            ))}
          </div>
        )}
      </section>
    </div>
  );
}
