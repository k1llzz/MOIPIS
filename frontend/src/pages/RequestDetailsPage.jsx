import { CheckCircle2, Download, FileText, Send, Undo2, XCircle } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { useParams } from "react-router-dom";
import { api } from "../api/client";
import StatusBadge from "../components/StatusBadge";
import { fieldLabel, fieldsToObject, formatDate, formatDateTime, fullName } from "../data/catalogs";
import { useAuth } from "../hooks/useAuth";

export default function RequestDetailsPage() {
  const { id } = useParams();
  const { role, user } = useAuth();
  const [request, setRequest] = useState(null);
  const [managers, setManagers] = useState([]);
  const [comment, setComment] = useState("");
  const [managerId, setManagerId] = useState("");
  const [orderDate, setOrderDate] = useState(() => new Date().toISOString().slice(0, 10));
  const [orderTitle, setOrderTitle] = useState("");
  const [orderBasis, setOrderBasis] = useState("");
  const [orderContent, setOrderContent] = useState("");
  const [responsiblePerson, setResponsiblePerson] = useState("");
  const [fieldErrors, setFieldErrors] = useState({});
  const [error, setError] = useState("");
  const [success, setSuccess] = useState("");
  const [loading, setLoading] = useState(false);

  async function load() {
    setError("");
    const data = await api.get(`/document-requests/${id}`);
    setRequest(data);
    setComment(data.comment || "");
    if (data.manager_id) setManagerId(String(data.manager_id));
  }

  useEffect(() => {
    load().catch((err) => setError(err.message));
    if (["hr", "admin"].includes(role)) {
      api.get("/dictionaries/managers").then(setManagers).catch(() => setManagers([]));
    }
  }, [id, role]);

  const fieldValues = useMemo(() => fieldsToObject(request?.fields), [request]);
  const isOwnRequest = request && user?.employee?.id === request.employee?.id;
  const canSubmit = request && user?.employee?.id === request.employee?.id && ["Черновик", "Возвращена на доработку"].includes(request.status);
  const canHrProcess = request && ["hr", "admin"].includes(role) && !isOwnRequest && ["Отправлена", "На проверке у кадрового отдела", "Возвращена на доработку"].includes(request.status);
  const canManagerProcess =
    request &&
    ["manager", "admin"].includes(role) &&
    request.status === "На утверждении у руководителя" &&
    request.order &&
    !isOwnRequest &&
    (role === "admin" || request.manager_id === user?.id);
  const canCreateOrder = request && ["hr", "admin"].includes(role) && !isOwnRequest && ["Отправлена", "На проверке у кадрового отдела"].includes(request.status) && !request.order;
  const hasAvailableActions = Boolean(canSubmit || canHrProcess || canManagerProcess || canCreateOrder);

  function buildOrderDefaults(data) {
    if (!data) return {};
    const values = fieldsToObject(data.fields);
    const employeeName = fullName(data.employee);
    const titleByCode = {
      scheduled_vacation: "предоставлении отпуска по графику",
      unscheduled_vacation: "предоставлении отпуска вне графика",
      unpaid_vacation: "предоставлении отпуска без сохранения заработной платы",
      sick_leave: "учете временной нетрудоспособности",
      dismissal: "увольнении сотрудника",
      transfer: "переводе сотрудника",
      personal_data_change: "изменении персональных данных",
    };
    let content = `Оформить кадровое решение по заявке №${data.id}`;
    if (["scheduled_vacation", "unscheduled_vacation", "unpaid_vacation"].includes(data.document_type.code)) {
      content = `Предоставить ${employeeName}, ${data.employee.position}, отпуск с ${values.start_date} по ${values.end_date} продолжительностью ${values.days_count} календарных дней`;
    }
    if (data.document_type.code === "sick_leave") {
      content = `Принять к учету временную нетрудоспособность ${employeeName} за период с ${values.sick_start_date} по ${values.sick_end_date}`;
    }
    if (data.document_type.code === "dismissal") {
      content = `Уволить ${employeeName}, ${data.employee.position}, ${values.dismissal_date} по собственному желанию`;
    }
    if (data.document_type.code === "transfer") {
      content = `Перевести ${employeeName} на должность ${values.new_position} в подразделение ${values.new_department} с ${values.transfer_date}`;
    }
    if (data.document_type.code === "personal_data_change") {
      content = `Внести изменение персональных данных ${employeeName}: ${values.data_type} с «${values.old_value}» на «${values.new_value}»`;
    }
    return {
      orderTitle: titleByCode[data.document_type.code] || data.document_type.name.toLowerCase(),
      orderBasis: values.reason || `кадровой заявки №${data.id}`,
      orderContent: content,
      responsiblePerson: user?.employee?.full_name || "",
    };
  }

  useEffect(() => {
    if (!request || request.order || !["hr", "admin"].includes(role)) return;
    const defaults = buildOrderDefaults(request);
    setOrderTitle((value) => value || defaults.orderTitle || "");
    setOrderBasis((value) => value || defaults.orderBasis || "");
    setOrderContent((value) => value || defaults.orderContent || "");
    setResponsiblePerson((value) => value || defaults.responsiblePerson || "");
  }, [request?.id, role]);

  async function runAction(action) {
    setLoading(true);
    setError("");
    setSuccess("");
    try {
      if (action === "submit") await api.post(`/document-requests/${id}/submit`, {});
      if (action === "take") await api.post(`/document-requests/${id}/hr-decision`, { action: "take" });
      if (action === "return") await api.post(`/document-requests/${id}/hr-decision`, { action: "return", comment });
      if (action === "send_to_manager") {
        await api.post(`/document-requests/${id}/hr-decision`, {
          action: "send_to_manager",
          manager_id: managerId ? Number(managerId) : null,
          comment,
        });
      }
      if (action === "approve") await api.post(`/document-requests/${id}/manager-decision`, { action: "approve", comment });
      if (action === "reject") await api.post(`/document-requests/${id}/manager-decision`, { action: "reject", comment });
      setSuccess("Действие выполнено");
      await load();
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  async function createOrder() {
    const nextErrors = {};
    if (!orderTitle.trim()) nextErrors.order_title = "Поле обязательно";
    if (!orderBasis.trim()) nextErrors.order_basis = "Поле обязательно";
    if (!orderContent.trim()) nextErrors.order_content = "Поле обязательно";
    if (!responsiblePerson.trim()) nextErrors.responsible_person = "Поле обязательно";
    setFieldErrors(nextErrors);
    if (Object.keys(nextErrors).length) {
      setError("Проверьте данные приказа");
      return;
    }
    setLoading(true);
    setError("");
    setSuccess("");
    try {
      await api.post(`/document-requests/${id}/order`, {
        manager_id: managerId ? Number(managerId) : null,
        order_date: orderDate || null,
        order_title: orderTitle,
        order_basis: orderBasis,
        content: orderContent,
        responsible_person: responsiblePerson,
      });
      setSuccess("Приказ сформирован");
      await load();
    } catch (err) {
      if (err.fieldErrors) setFieldErrors(err.fieldErrors);
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  async function exportDocx() {
    setError("");
    try {
      const lastName = request.employee.last_name || "employee";
      const fileName = request.order
        ? `prikaz_${lastName}_${request.order.order_number.replace("/", "_")}.docx`
        : `zayavlenie_${lastName}_${request.document_type.code}.docx`;
      await api.download(`/document-requests/${id}/export`, fileName);
    } catch (err) {
      if (err.fieldErrors) setFieldErrors(err.fieldErrors);
      setError(err.message);
    }
  }

  if (!request) {
    return (
      <section className="page">
        {error ? <div className="alert error">{error}</div> : <div className="card">Загрузка...</div>}
      </section>
    );
  }

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>{request.order && role === "manager" ? "Приказ" : "Заявка"} #{request.id}</h2>
          <p>{request.order && role === "manager" ? request.order.order_title || request.document_type.name : request.document_type.name}</p>
        </div>
        <StatusBadge status={request.status} />
      </div>

      {error && <div className="alert error">{error}</div>}
      {success && <div className="alert success">{success}</div>}

      <div className="split-layout">
        <div className="card">
          <div className="card-header">
            <h3>Данные заявки</h3>
            <button className="secondary-button" onClick={exportDocx}>
              <Download size={17} />
              Скачать документ
            </button>
          </div>

          <div className="details-grid">
            <span>Сотрудник</span>
            <strong>{fullName(request.employee)}</strong>
            <span>Должность</span>
            <strong>{request.employee.position}</strong>
            <span>Подразделение</span>
            <strong>{request.employee.department}</strong>
            <span>Создана</span>
            <strong>{formatDateTime(request.created_at)}</strong>
            <span>Обновлена</span>
            <strong>{formatDateTime(request.updated_at)}</strong>
            <span>Комментарий</span>
            <strong>{request.comment || "—"}</strong>
          </div>

          <div className="section-title">Поля исходной формы</div>
          <div className="field-list">
            {request.fields.map((field) => (
              <div key={field.id}>
                <span>{fieldLabel(field.field_name)}</span>
                <strong>{fieldValues[field.field_name] || "—"}</strong>
              </div>
            ))}
          </div>

          <div className="section-title">Файлы</div>
          {request.files.length ? (
            <ul className="plain-list">
              {request.files.map((file) => (
                <li key={file.id}>{file.file_name}</li>
              ))}
            </ul>
          ) : (
            <div className="muted">Файлы не прикреплены</div>
          )}
        </div>

        {(hasAvailableActions || request.order) && (
          <aside className="card compact-card">
            {hasAvailableActions && (
              <>
                <div className="card-header">
                  <h3>Действия</h3>
                </div>

                <label>
                  Комментарий
                  <textarea value={comment} onChange={(event) => setComment(event.target.value)} />
                </label>

                {canSubmit && (
                  <button className="primary-button full-width" disabled={loading} onClick={() => runAction("submit")}>
                    <Send size={17} />
                    Отправить заявку
                  </button>
                )}

                {canHrProcess && (
                  <div className="stack">
                    {request.status === "Отправлена" && (
                      <button className="secondary-button full-width" disabled={loading} onClick={() => runAction("take")}>
                        <FileText size={17} />
                        Взять на проверку
                      </button>
                    )}
                    <button className="secondary-button full-width" disabled={loading} onClick={() => runAction("return")}>
                      <Undo2 size={17} />
                      Вернуть на доработку
                    </button>
                    <label>
                      Руководитель
                      <select value={managerId} onChange={(event) => setManagerId(event.target.value)}>
                        <option value="">Любой руководитель</option>
                        {managers.map((manager) => (
                          <option value={manager.id} key={manager.id}>
                            {manager.employee?.full_name || manager.email}
                          </option>
                        ))}
                      </select>
                    </label>
                  </div>
                )}

                {canManagerProcess && (
                  <div className="stack">
                    <button className="primary-button full-width" disabled={loading} onClick={() => runAction("approve")}>
                      <CheckCircle2 size={17} />
                      Утвердить
                    </button>
                    <button className="danger-button full-width" disabled={loading} onClick={() => runAction("reject")}>
                      <XCircle size={17} />
                      Отклонить
                    </button>
                  </div>
                )}
              </>
            )}

            {canCreateOrder && (
              <div className="order-form">
              <div className="section-title">Приказ</div>
              <div className="muted">Номер приказа будет присвоен автоматически сервером в формате 0001/2026.</div>
              <label>
                Дата приказа
                <input type="date" value={orderDate} onChange={(event) => setOrderDate(event.target.value)} />
                {fieldErrors.order_date && <span className="field-error">{fieldErrors.order_date}</span>}
              </label>
              <label>
                Руководитель
                <select value={managerId} onChange={(event) => setManagerId(event.target.value)}>
                  <option value="">Назначить автоматически</option>
                  {managers.map((manager) => (
                    <option value={manager.id} key={manager.id}>
                      {manager.employee?.full_name || manager.email}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Заголовок приказа
                <input value={orderTitle} onChange={(event) => setOrderTitle(event.target.value)} />
                {fieldErrors.order_title && <span className="field-error">{fieldErrors.order_title}</span>}
              </label>
              <label>
                Основание
                <textarea value={orderBasis} onChange={(event) => setOrderBasis(event.target.value)} />
                {fieldErrors.order_basis && <span className="field-error">{fieldErrors.order_basis}</span>}
              </label>
              <label>
                Содержание
                <textarea required value={orderContent} onChange={(event) => setOrderContent(event.target.value)} />
                {fieldErrors.order_content && <span className="field-error">{fieldErrors.order_content}</span>}
              </label>
              <label>
                Ответственный
                <input value={responsiblePerson} onChange={(event) => setResponsiblePerson(event.target.value)} />
                {fieldErrors.responsible_person && <span className="field-error">{fieldErrors.responsible_person}</span>}
              </label>
              <button className="primary-button full-width" disabled={loading} onClick={createOrder}>
                <Send size={17} />
                Сформировать и отправить
              </button>
            </div>
            )}

            {request.order && (
              <div className={hasAvailableActions ? "order-summary" : "order-summary no-actions"}>
              <div className="section-title">Приказ сформирован</div>
              <p>№ {request.order.order_number} от {formatDate(request.order.order_date)}</p>
              <p>{request.order.order_title}</p>
              <p>Основание: {request.order.order_basis}</p>
              <p>{request.order.content}</p>
              <p>Ответственный: {request.order.responsible_person}</p>
            </div>
            )}
          </aside>
        )}
      </div>
    </section>
  );
}
