import { RefreshCw } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { api } from "../api/client";
import RequestTable from "../components/RequestTable";
import { useAuth } from "../hooks/useAuth";

export default function RequestsPage({ mode = "default" }) {
  const { role, user } = useAuth();
  const [requests, setRequests] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");

  async function load() {
    setLoading(true);
    setError("");
    try {
      setRequests(await api.get("/document-requests"));
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    load();
  }, []);

  const filtered = useMemo(() => {
    if (mode === "manager") return requests.filter((item) => item.status === "На утверждении у руководителя");
    if (mode === "hr") {
      return requests.filter((item) =>
        ["Отправлена", "На проверке у кадрового отдела", "Возвращена на доработку"].includes(item.status) && item.employee?.id !== user?.employee?.id,
      );
    }
    return requests;
  }, [requests, mode]);

  const title = mode === "manager" ? "Приказы на утверждение" : mode === "hr" ? "Проверка кадровых заявок" : role === "employee" ? "Мои заявки" : "Заявки";

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>{title}</h2>
          <p>Таблица кадровых заявок со статусами и действиями</p>
        </div>
        <button className="secondary-button" onClick={load}>
          <RefreshCw size={17} />
          Обновить
        </button>
      </div>

      {error && <div className="alert error">{error}</div>}
      {loading ? <div className="card">Загрузка...</div> : <RequestTable requests={filtered} />}
    </section>
  );
}
