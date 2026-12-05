import { Archive, CheckCircle2, Download, FileText, Flag, Send, Undo2, XCircle } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { Link, useParams } from "react-router-dom";
import { api } from "../api/client";
import StatusBadge from "../components/StatusBadge";
import { fieldLabel, fieldsToObject, formatDate, formatDateTime, fullName } from "../data/catalogs";
import { useAuth } from "../hooks/useAuth";

export default function RequestDetailsPage() {
  const { id } = useParams();
  const { role, user } = useAuth();
  const [request, setRequest] = useState(null);
  const [processInfo, setProcessInfo] = useState(null);
  const [candidates, setCandidates] = useState([]);
  const [memberId, setMemberId] = useState("");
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
    setProcessInfo(await api.get(`/document-requests/${id}/process`).catch(() => null));
    if (data.document_type.code === "summary_order" && ["hr", "admin"].includes(role)) {
      // кандидаты в состав: заявки, ожидающие решения кадрового отдела (кроме больничных, переводов и сводных)
      const all = await api.get("/document-requests").catch(() => []);
      setCandidates(
        all.filter(
          (item) =>
            ["Отправлена", "На проверке у кадрового отдела"].includes(item.status) &&
            !["summary_order", "transfer", "sick_leave"].includes(item.document_type.code) &&
            item.employee.id !== user?.employee?.id,
        ),
      );
    }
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
  const isSummary = request?.document_type?.code === "summary_order";
  // Допустимые решения приходят из исполнителя процессов (шаблон + права доступа группы к состоянию).
  // Здесь дополнительно скрываются решения, запрещенные прикладными правилами (автор, самоутверждение).
  const decisions = (processInfo?.decisions || []).filter((decision) => {
    if (decision.code === "submit") return isOwnRequest;
    if (decision.code === "make_order") return false;
    if (["approve", "reject"].includes(decision.code)) {
      return Boolean(request?.order || isSummary) && !isOwnRequest && (role === "admin" || request?.manager_id === user?.id);
    }
    return !isOwnRequest || isSummary;
  });
  const canCreateOrder =
    request && !isOwnRequest && !request.order && (processInfo?.decisions || []).some((decision) => decision.code === "make_order");
  const hasAvailableActions = Boolean(decisions.length || canCreateOrder);
  const decisionIcons = {
    submit: Send,
    take: FileText,
    return: Undo2,
    approve: CheckCircle2,
    reject: XCircle,
    complete: Flag,
    accept: Archive,
    send_to_approval: Send,
    visa_ok: CheckCircle2,
    visa_no: XCircle,
  };
  const decisionStyles = {
    submit: "primary-button",
    approve: "primary-button",
    reject: "danger-button",
    send_to_approval: "primary-button",
    visa_ok: "primary-button",
    visa_no: "danger-button",
  };
  const members = (processInfo?.links || []).filter((link) => link.direction === "member");
  const owners = (processInfo?.links || []).filter((link) => link.direction === "owner" && !link.d_unlink);
  const canAddMembers = isSummary && ["hr", "admin"].includes(role) && request?.status === "Формирование состава";

  async function withReload(action, message) {
    setLoading(true);
    setError("");
    setSuccess("");
    try {
      await action();
      setSuccess(message);
      await load();
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  function addMember() {
    return withReload(async () => {
      await api.post(`/document-requests/${id}/members`, { member_id: Number(memberId) });
      setMemberId("");
    }, "Заявка включена в состав");
  }

  function subprocessDecision(processId, code) {
    return withReload(
      () => api.post(`/document-requests/${id}/subprocesses/${processId}/decisions`, { code, comment: comment || null }),
      "Решение по подпроцессу принято",
    );
  }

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
      else await api.post(`/document-requests/${id}/decisions`, { code: action, comment: comment || null });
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
          <h2>{isSummary ? "Сводный приказ" : request.order && role === "manager" ? "Приказ" : "Заявка"} #{request.id}</h2>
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

                <div className="stack">
                  {decisions.map((decision) => {
                    const Icon = decisionIcons[decision.code] || CheckCircle2;
                    return (
                      <button
                        key={decision.code}
                        className={`${decisionStyles[decision.code] || "secondary-button"} full-width`}
                        disabled={loading}
                        onClick={() => runAction(decision.code)}
                      >
                        <Icon size={17} />
                        {decision.name}
                      </button>
                    );
                  })}
                </div>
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

      {processInfo && (
        <div className="card">
          <div className="card-header">
            <h3>Процесс: {processInfo.template_name}</h3>
            <span className="muted">
              Экземпляр №{processInfo.id_process} · {processInfo.d_end ? `завершен ${formatDateTime(processInfo.d_end)}` : "выполняется"}
            </span>
          </div>
          <div className="section-title">Траектория</div>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>№</th>
                  <th>Состояние</th>
                  <th>Вход в состояние</th>
                  <th>Решение</th>
                  <th>Принял</th>
                  <th>Время решения</th>
                  <th>Комментарий</th>
                </tr>
              </thead>
              <tbody>
                {processInfo.trajectory.map((position) => (
                  <tr key={position.num_pos}>
                    <td>{position.num_pos}</td>
                    <td>{position.state_name}</td>
                    <td>{formatDateTime(position.d_beg)}</td>
                    <td>{position.dec_name || (processInfo.d_end ? "—" : "текущая позиция")}</td>
                    <td>{position.person || "—"}</td>
                    <td>{position.d_time ? formatDateTime(position.d_time) : "—"}</td>
                    <td>{position.comment || "—"}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {isSummary && processInfo && (
        <div className="card">
          <div className="card-header">
            <h3>Состав сводного приказа</h3>
            <span className="muted">Роль «Состав» · заявок: {members.filter((link) => !link.d_unlink).length}</span>
          </div>
          {members.length ? (
            <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th>Заявка</th>
                    <th>Сотрудник</th>
                    <th>Состояние процесса заявки</th>
                    <th>Включена</th>
                  </tr>
                </thead>
                <tbody>
                  {members.map((link) => (
                    <tr key={link.id_link}>
                      <td>
                        <Link to={`/requests/${link.id_prod}`}>
                          #{link.id_prod} {link.document_type}
                        </Link>
                      </td>
                      <td>{link.employee}</td>
                      <td>{link.state_name}</td>
                      <td>{formatDateTime(link.d_link)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : (
            <div className="muted">Состав пуст: включите заявки, ожидающие решения кадрового отдела.</div>
          )}
          {canAddMembers && (
            <div className="inline-form">
              <select value={memberId} onChange={(event) => setMemberId(event.target.value)}>
                <option value="">Выберите заявку</option>
                {candidates.map((item) => (
                  <option value={item.id} key={item.id}>
                    #{item.id} {item.document_type.name} — {fullName(item.employee)} ({item.status})
                  </option>
                ))}
              </select>
              <button className="secondary-button" disabled={!memberId || loading} onClick={addMember}>
                <Send size={17} />
                Включить в состав
              </button>
            </div>
          )}
        </div>
      )}

      {owners.length > 0 && (
        <div className="card">
          <div className="card-header">
            <h3>Входит в состав</h3>
          </div>
          {owners.map((link) => (
            <p key={link.id_link}>
              <Link to={`/requests/${link.id_prod}`}>
                {link.document_type} #{link.id_prod}
              </Link>{" "}
              · роль «{link.role_name}» · состояние: {link.state_name}
            </p>
          ))}
        </div>
      )}

      {processInfo?.subprocesses?.length > 0 && (
        <div className="card">
          <div className="card-header">
            <h3>Подпроцессы (параллельное визирование)</h3>
          </div>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>№</th>
                  <th>Подпроцесс</th>
                  <th>Состояние</th>
                  <th>Последнее решение</th>
                  <th>Действия</th>
                </tr>
              </thead>
              <tbody>
                {processInfo.subprocesses.map((sub) => {
                  const last = [...sub.trajectory].reverse().find((position) => position.dec_name);
                  return (
                    <tr key={sub.id_link} className={sub.active ? "" : "muted"}>
                      <td>{sub.id_process}</td>
                      <td>
                        {sub.template_name}
                        {!sub.active && " (отменен)"}
                      </td>
                      <td>{sub.state_name}</td>
                      <td>{last ? `${last.dec_name} — ${last.person || "—"}` : "—"}</td>
                      <td>
                        <div className="inline-actions">
                          {!isOwnRequest &&
                            sub.decisions.map((decision) => {
                              const Icon = decisionIcons[decision.code] || CheckCircle2;
                              return (
                                <button
                                  key={decision.code}
                                  className={decisionStyles[decision.code] || "secondary-button"}
                                  disabled={loading}
                                  onClick={() => subprocessDecision(sub.id_process, decision.code)}
                                >
                                  <Icon size={16} />
                                  {decision.name}
                                </button>
                              );
                            })}
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {processInfo?.events?.length > 0 && (
        <div className="card">
          <div className="card-header">
            <h3>События взаимодействия</h3>
            <span className="muted">Асинхронные сигналы между процессами</span>
          </div>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>№</th>
                  <th>Вид</th>
                  <th>От процесса</th>
                  <th>Кому</th>
                  <th>Решение</th>
                  <th>Обработано</th>
                  <th>Результат</th>
                </tr>
              </thead>
              <tbody>
                {processInfo.events.map((event) => (
                  <tr key={event.id_event}>
                    <td>{event.id_event}</td>
                    <td>{event.kind}</td>
                    <td>{event.id_src ?? "—"}</td>
                    <td>{event.id_process}</td>
                    <td>{event.dec_name}</td>
                    <td>{event.d_done ? formatDateTime(event.d_done) : "в очереди"}</td>
                    <td>{event.o_res === 1 ? "OK" : event.o_msg || "—"}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
    </section>
  );
}
