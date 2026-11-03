import { ClipboardList, ScrollText, UserPlus, Users } from "lucide-react";
import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";

export default function AdminDashboard() {
  const [users, setUsers] = useState([]);
  const [registrationRequests, setRegistrationRequests] = useState([]);
  const [logs, setLogs] = useState([]);
  const [error, setError] = useState("");

  useEffect(() => {
    Promise.all([api.get("/users"), api.get("/registration-requests"), api.get("/action-logs")])
      .then(([usersData, registrationData, logsData]) => {
        setUsers(usersData);
        setRegistrationRequests(registrationData);
        setLogs(logsData.items || []);
      })
      .catch((err) => setError(err.message));
  }, []);

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>Панель администратора</h2>
          <p>Пользователи, регистрационные заявки и журнал действий</p>
        </div>
      </div>

      {error && <div className="alert error">{error}</div>}

      <div className="metric-grid">
        <article className="metric-card">
          <Users size={22} />
          <span>Пользователи</span>
          <strong>{users.length}</strong>
        </article>
        <article className="metric-card">
          <UserPlus size={22} />
          <span>Новые регистрации</span>
          <strong>{registrationRequests.filter((item) => item.status === "Новая").length}</strong>
        </article>
        <article className="metric-card">
          <ScrollText size={22} />
          <span>События</span>
          <strong>{logs.length}</strong>
        </article>
      </div>

      <div className="action-row">
        <Link className="action-tile" to="/admin/registration">
          <UserPlus size={20} />
          <span>Заявки на регистрацию</span>
        </Link>
        <Link className="action-tile" to="/admin/users">
          <Users size={20} />
          <span>Пользователи</span>
        </Link>
        <Link className="action-tile" to="/admin/logs">
          <ClipboardList size={20} />
          <span>Журнал действий</span>
        </Link>
      </div>
    </section>
  );
}
