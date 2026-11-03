import { CheckCircle2, ClipboardList, FilePlus2, ShieldCheck, UserPlus } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";
import RequestTable from "../components/RequestTable";
import { roleLabels } from "../data/catalogs";
import { useAuth } from "../hooks/useAuth";

export default function Dashboard() {
  const { role, user } = useAuth();
  const [requests, setRequests] = useState([]);
  const [error, setError] = useState("");

  useEffect(() => {
    api
      .get("/document-requests")
      .then(setRequests)
      .catch((err) => setError(err.message));
  }, []);

  const stats = useMemo(
    () => ({
      total: requests.length,
      active: requests.filter((item) => !["Завершена", "Отклонена"].includes(item.status)).length,
      approved: requests.filter((item) => item.status === "Утверждена" || item.status === "Завершена").length,
    }),
    [requests],
  );

  const quickActions = {
    employee: [
      { to: "/requests/new", label: "Новая заявка", icon: FilePlus2 },
      { to: "/requests", label: "Мои заявки", icon: ClipboardList },
    ],
    hr: [
      { to: "/hr/review", label: "Проверка заявок", icon: ClipboardList },
      { to: "/hr/registration/new", label: "Регистрация пользователя", icon: UserPlus },
    ],
    manager: [
      { to: "/manager/approvals", label: "На утверждении", icon: ShieldCheck },
      { to: "/requests", label: "Все доступные заявки", icon: ClipboardList },
    ],
  };

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>Главная панель</h2>
          <p>{roleLabels[role]} · {user?.employee?.department || "ООО «ВЛК-ОЙЛ»"}</p>
        </div>
      </div>

      {error && <div className="alert error">{error}</div>}

      <div className="metric-grid">
        <article className="metric-card">
          <ClipboardList size={22} />
          <span>Всего заявок</span>
          <strong>{stats.total}</strong>
        </article>
        <article className="metric-card">
          <ShieldCheck size={22} />
          <span>В работе</span>
          <strong>{stats.active}</strong>
        </article>
        <article className="metric-card">
          <CheckCircle2 size={22} />
          <span>Утверждено</span>
          <strong>{stats.approved}</strong>
        </article>
      </div>

      <div className="action-row">
        {(quickActions[role] || []).map((item) => {
          const Icon = item.icon;
          return (
            <Link className="action-tile" key={item.to} to={item.to}>
              <Icon size={20} />
              <span>{item.label}</span>
            </Link>
          );
        })}
      </div>

      <div className="card">
        <div className="card-header">
          <h3>Последние заявки</h3>
        </div>
        <RequestTable requests={requests.slice(0, 6)} />
      </div>
    </section>
  );
}

