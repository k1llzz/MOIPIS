import { Download, FilePlus2, RefreshCw, UserRound } from "lucide-react";
import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";
import StatusBadge from "../components/StatusBadge";
import { formatDateTime, fullName, roleLabels } from "../data/catalogs";
import { useAuth } from "../hooks/useAuth";

function canDownload(request) {
  return Boolean(request.order) || ["Отправлена", "На проверке у кадрового отдела", "На утверждении у руководителя", "Утверждена", "Завершена"].includes(request.status);
}

export default function ProfilePage() {
  const { user, role } = useAuth();
  const [requests, setRequests] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");

  async function load() {
    setLoading(true);
    setError("");
    try {
      setRequests(await api.get("/document-requests/my"));
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    load();
  }, []);

  async function downloadDocument(request) {
    const lastName = request.employee?.last_name || "employee";
    const filename = request.order
      ? `prikaz_${lastName}_${request.order.order_number.replace("/", "_")}.docx`
      : `zayavlenie_${lastName}_${request.document_type.code}.docx`;
    try {
      await api.download(`/document-requests/${request.id}/export`, filename);
    } catch (err) {
      setError(err.message);
    }
  }

  const employee = user?.employee;

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>Личный кабинет</h2>
          <p>Личные данные сотрудника и собственные кадровые документы</p>
        </div>
        <div className="button-row">
          <button className="secondary-button" onClick={load}>
            <RefreshCw size={17} />
            Обновить
          </button>
          <Link className="primary-button" to="/requests/new">
            <FilePlus2 size={17} />
            Создать документ
          </Link>
        </div>
      </div>

      {error && <div className="alert error">{error}</div>}

      <div className="profile-grid">
        <article className="card">
          <div className="card-header">
            <h3>
              <UserRound size={20} />
              Данные сотрудника
            </h3>
          </div>
          <div className="details-grid">
            <span>ФИО</span>
            <strong>{fullName(employee)}</strong>
            <span>Должность</span>
            <strong>{employee?.position || "—"}</strong>
            <span>Подразделение</span>
            <strong>{employee?.department || "—"}</strong>
            <span>Email</span>
            <strong>{employee?.email || user?.email || "—"}</strong>
            <span>Телефон</span>
            <strong>{employee?.phone || "—"}</strong>
            <span>Роль</span>
            <strong>{roleLabels[role] || role}</strong>
          </div>
        </article>

        <article className="card">
          <div className="card-header">
            <h3>Мои документы</h3>
          </div>
          {loading ? (
            <div className="muted">Загрузка...</div>
          ) : requests.length ? (
            <div className="table-wrap embedded-table">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>Тип документа</th>
                    <th>Статус</th>
                    <th>Создан</th>
                    <th>Изменен</th>
                    <th></th>
                  </tr>
                </thead>
                <tbody>
                  {requests.map((request) => (
                    <tr key={request.id}>
                      <td>{request.document_type?.name}</td>
                      <td>
                        <StatusBadge status={request.status} />
                      </td>
                      <td>{formatDateTime(request.created_at)}</td>
                      <td>{formatDateTime(request.updated_at)}</td>
                      <td className="align-right profile-actions">
                        <Link className="table-link" to={`/requests/${request.id}`}>
                          Открыть
                        </Link>
                        {canDownload(request) && (
                          <button className="table-action-button" onClick={() => downloadDocument(request)} title="Скачать документ">
                            <Download size={16} />
                          </button>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : (
            <div className="empty-state">У вас пока нет кадровых документов</div>
          )}
        </article>
      </div>
    </section>
  );
}
