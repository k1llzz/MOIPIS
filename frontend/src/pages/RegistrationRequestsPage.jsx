import { CheckCircle2, RefreshCw, XCircle } from "lucide-react";
import { useEffect, useState } from "react";
import { api } from "../api/client";
import StatusBadge from "../components/StatusBadge";
import { formatDateTime, roleLabels } from "../data/catalogs";

export default function RegistrationRequestsPage() {
  const [requests, setRequests] = useState([]);
  const [review, setReview] = useState({});
  const [error, setError] = useState("");
  const [success, setSuccess] = useState("");

  async function load() {
    setError("");
    try {
      setRequests(await api.get("/registration-requests"));
    } catch (err) {
      setError(err.message);
    }
  }

  useEffect(() => {
    load();
  }, []);

  function updateReview(id, name, value) {
    setReview((current) => ({ ...current, [id]: { ...current[id], [name]: value } }));
  }

  async function submitReview(id, decision) {
    setError("");
    setSuccess("");
    const itemReview = review[id] || {};
    try {
      await api.post(`/registration-requests/${id}/review`, {
        decision,
        password: decision === "approve" ? itemReview.password || "ChangeMe123" : null,
        role_name: itemReview.role_name || null,
        comment: itemReview.comment || null,
      });
      setSuccess(decision === "approve" ? "Пользователь создан" : "Заявка отклонена");
      await load();
    } catch (err) {
      setError(err.message);
    }
  }

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>Заявки на регистрацию пользователей</h2>
          <p>Рассмотрение заявок от кадрового отдела</p>
        </div>
        <button className="secondary-button" onClick={load}>
          <RefreshCw size={17} />
          Обновить
        </button>
      </div>

      {error && <div className="alert error">{error}</div>}
      {success && <div className="alert success">{success}</div>}

      <div className="cards-list">
        {requests.map((item) => (
          <article className="card" key={item.id}>
            <div className="card-header">
              <h3>{item.last_name} {item.first_name} {item.middle_name}</h3>
              <StatusBadge status={item.status} />
            </div>
            <div className="details-grid">
              <span>Email</span>
              <strong>{item.email}</strong>
              <span>Должность</span>
              <strong>{item.position}</strong>
              <span>Подразделение</span>
              <strong>{item.department}</strong>
              <span>Запрошенная роль</span>
              <strong>{roleLabels[item.requested_role] || item.requested_role}</strong>
              <span>Создана</span>
              <strong>{formatDateTime(item.created_at)}</strong>
            </div>

            {item.status === "Новая" && (
              <div className="review-grid">
                <label>
                  Роль
                  <select
                    value={review[item.id]?.role_name || item.requested_role}
                    onChange={(event) => updateReview(item.id, "role_name", event.target.value)}
                  >
                    {Object.entries(roleLabels).map(([code, label]) => (
                      <option value={code} key={code}>
                        {label}
                      </option>
                    ))}
                  </select>
                </label>
                <label>
                  Временный пароль
                  <input value={review[item.id]?.password || ""} onChange={(event) => updateReview(item.id, "password", event.target.value)} placeholder="ChangeMe123" />
                </label>
                <label className="span-2">
                  Комментарий
                  <textarea value={review[item.id]?.comment || ""} onChange={(event) => updateReview(item.id, "comment", event.target.value)} />
                </label>
                <div className="button-row span-2">
                  <button className="primary-button" onClick={() => submitReview(item.id, "approve")}>
                    <CheckCircle2 size={17} />
                    Одобрить
                  </button>
                  <button className="danger-button" onClick={() => submitReview(item.id, "reject")}>
                    <XCircle size={17} />
                    Отклонить
                  </button>
                </div>
              </div>
            )}
          </article>
        ))}
      </div>
    </section>
  );
}
