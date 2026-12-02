import { Copy, GitBranch, RefreshCw } from "lucide-react";
import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";
import { formatDateTime } from "../data/catalogs";
import { useAuth } from "../hooks/useAuth";

function buildTree(items) {
  const byParent = new Map();
  items.forEach((item) => {
    const key = item.parent_id ?? 0;
    if (!byParent.has(key)) byParent.set(key, []);
    byParent.get(key).push(item);
  });
  return byParent;
}

function ClassifierNode({ node, byParent, selectedId, onSelect, depth = 0 }) {
  const children = byParent.get(node.id_type_pr) || [];
  return (
    <>
      <li style={{ paddingLeft: depth * 18 }}>
        {node.is_template ? (
          <button
            className={node.id_type_pr === selectedId ? "link-button active" : "link-button"}
            onClick={() => onSelect(node.id_type_pr)}
          >
            <GitBranch size={15} /> {node.name}
          </button>
        ) : (
          <strong>{node.name}</strong>
        )}
        {node.is_template && (
          <span className="muted">
            {" "}
            · {node.class_name || "все типы документов"} · экземпляров: {node.instances}
          </span>
        )}
      </li>
      {children.map((child) => (
        <ClassifierNode
          key={child.id_type_pr}
          node={child}
          byParent={byParent}
          selectedId={selectedId}
          onSelect={onSelect}
          depth={depth + 1}
        />
      ))}
    </>
  );
}

export default function ProcessesPage() {
  const { role } = useAuth();
  const [types, setTypes] = useState([]);
  const [selectedId, setSelectedId] = useState(null);
  const [details, setDetails] = useState(null);
  const [instances, setInstances] = useState([]);
  const [events, setEvents] = useState([]);
  const [copyName, setCopyName] = useState("");
  const [error, setError] = useState("");
  const [success, setSuccess] = useState("");

  async function load() {
    setError("");
    try {
      const [typesData, instancesData, eventsData] = await Promise.all([
        api.get("/processes/types"),
        api.get("/processes/instances"),
        api.get("/processes/events"),
      ]);
      setTypes(typesData);
      setInstances(instancesData);
      setEvents(eventsData);
      if (!selectedId) {
        // ?template=<название> открывает нужный шаблон (удобно для ссылок из документации)
        const wanted = new URLSearchParams(window.location.search).get("template");
        const firstTemplate =
          typesData.find((item) => item.is_template && item.name === wanted) || typesData.find((item) => item.is_template);
        if (firstTemplate) setSelectedId(firstTemplate.id_type_pr);
      }
    } catch (err) {
      setError(err.message);
    }
  }

  useEffect(() => {
    load();
  }, []);

  useEffect(() => {
    if (!selectedId) return;
    api
      .get(`/processes/types/${selectedId}`)
      .then(setDetails)
      .catch((err) => setError(err.message));
  }, [selectedId]);

  async function copyTemplate() {
    setError("");
    setSuccess("");
    try {
      const created = await api.post(`/processes/types/${selectedId}/copy`, { name: copyName });
      setSuccess(`Шаблон «${created.name}» создан по прототипу`);
      setCopyName("");
      await load();
      setSelectedId(created.id_type_pr);
    } catch (err) {
      setError(err.message);
    }
  }

  const byParent = buildTree(types);
  const roots = byParent.get(0) || [];

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>Процессы</h2>
          <p>Классификатор процессов, шаблоны и исполняемые экземпляры</p>
        </div>
        <button className="secondary-button" onClick={load}>
          <RefreshCw size={17} />
          Обновить
        </button>
      </div>

      {error && <div className="alert error">{error}</div>}
      {success && <div className="alert success">{success}</div>}

      <div className="split-layout">
        <div className="card">
          <div className="card-header">
            <h3>Классификатор процессов</h3>
          </div>
          <ul className="plain-list" style={{ listStyle: "none", paddingLeft: 0 }}>
            {roots.map((node) => (
              <ClassifierNode key={node.id_type_pr} node={node} byParent={byParent} selectedId={selectedId} onSelect={setSelectedId} />
            ))}
          </ul>
        </div>

        {role === "admin" && details && (
          <aside className="card compact-card">
            <div className="card-header">
              <h3>Новый шаблон по прототипу</h3>
            </div>
            <p className="muted">Будут скопированы состояния, решения, права доступа и сторожевые условия шаблона «{details.process.name}».</p>
            <label>
              Название шаблона
              <input value={copyName} onChange={(event) => setCopyName(event.target.value)} />
            </label>
            <button className="primary-button full-width" disabled={copyName.trim().length < 3} onClick={copyTemplate}>
              <Copy size={17} />
              Скопировать шаблон
            </button>
          </aside>
        )}
      </div>

      {details && (
        <div className="card">
          <div className="card-header">
            <h3>Шаблон: {details.process.name}</h3>
            <span className="muted">N = {details.process.n} экземпляр(а) на объект</span>
          </div>
          {details.process.descr && <p className="muted">{details.process.descr}</p>}

          <div className="section-title">Состояния</div>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Ид.</th>
                  <th>Состояние</th>
                  <th>Тип</th>
                  <th>Допустимые решения</th>
                  <th>Доступ групп</th>
                </tr>
              </thead>
              <tbody>
                {details.states.map((state) => (
                  <tr key={state.id_state}>
                    <td>{state.id_state}</td>
                    <td>{state.name}</td>
                    <td>{state.flag_beg ? "начальное" : state.flag_end ? "конечное" : "—"}</td>
                    <td>{state.decisions.join(", ") || "—"}</td>
                    <td>{state.groups.join(", ") || "—"}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          {(details.roles.length > 0 || details.actions.length > 0) && (
            <>
              <div className="section-title">Роли взаимодействия</div>
              {details.roles.length ? (
                <div className="table-wrap">
                  <table>
                    <thead>
                      <tr>
                        <th>Роль</th>
                        <th>Вид</th>
                        <th>Участник / подпроцесс</th>
                        <th>Назначение</th>
                        <th>Кол-во</th>
                      </tr>
                    </thead>
                    <tbody>
                      {details.roles.map((item) => (
                        <tr key={item.id_role}>
                          <td>{item.name}</td>
                          <td>{item.kind === "MEMBER" ? "назначение участника" : "порождение подпроцесса"}</td>
                          <td>{item.child_template || item.class_name || "любой класс"}</td>
                          <td>{item.assign_state ? `в состоянии «${item.assign_state}», решение «${item.assign_decision}»` : "—"}</td>
                          <td>
                            {item.min_cnt}..{item.max_cnt}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ) : (
                <div className="muted">Шаблон не владеет ролями.</div>
              )}
              <div className="section-title">Операторы при входе в состояние</div>
              {details.actions.length ? (
                <div className="table-wrap">
                  <table>
                    <thead>
                      <tr>
                        <th>Состояние</th>
                        <th>№</th>
                        <th>Оператор</th>
                        <th>Роль</th>
                        <th>Решение</th>
                      </tr>
                    </thead>
                    <tbody>
                      {details.actions.map((item) => (
                        <tr key={`${item.state_name}-${item.num_act}`}>
                          <td>{item.state_name}</td>
                          <td>{item.num_act}</td>
                          <td>{{ FORK: "разветвление (FORK)", SIGNAL: "сигнал участникам", SIGNAL_OWNER: "сигнал владельцу" }[item.kind]}</td>
                          <td>{item.role_name || "владелец"}</td>
                          <td>{item.decision || "—"}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ) : (
                <div className="muted">Операторов нет.</div>
              )}
            </>
          )}

          <div className="section-title">Переходы (сторожевые условия в ДНФ)</div>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Группы</th>
                  <th>Состояние</th>
                  <th>Решение</th>
                  <th>Конъюнкция</th>
                  <th>Следующее состояние</th>
                </tr>
              </thead>
              <tbody>
                {details.transitions.map((row, index) => (
                  <tr key={index}>
                    <td>{row.groups || "—"}</td>
                    <td>{row.state_name || "—"}</td>
                    <td>{row.dec_name || "—"}</td>
                    <td>
                      <code>{row.guard}</code>
                    </td>
                    <td>{row.next_state_name}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      <div className="card">
        <div className="card-header">
          <h3>Журнал событий взаимодействия</h3>
          <span className="muted">Последние 100 асинхронных событий</span>
        </div>
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>№</th>
                <th>Вид</th>
                <th>Отправитель</th>
                <th>Получатель</th>
                <th>Решение</th>
                <th>Обработано</th>
                <th>Результат</th>
              </tr>
            </thead>
            <tbody>
              {events.map((item) => (
                <tr key={item.id_event}>
                  <td>{item.id_event}</td>
                  <td>{item.kind}</td>
                  <td>{item.src_request ? <Link to={`/requests/${item.src_request}`}>заявка #{item.src_request}</Link> : "—"}</td>
                  <td>
                    <Link to={`/requests/${item.dst_request}`}>заявка #{item.dst_request}</Link> (процесс {item.id_process})
                  </td>
                  <td>{item.decision}</td>
                  <td>{item.d_done ? formatDateTime(item.d_done) : "в очереди"}</td>
                  <td>{item.o_res === 1 ? "OK" : item.o_msg || "—"}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      <div className="card">
        <div className="card-header">
          <h3>Экземпляры процессов</h3>
        </div>
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>№</th>
                <th>Заявка</th>
                <th>Шаблон</th>
                <th>Текущее состояние</th>
                <th>Позиций</th>
                <th>Начало</th>
                <th>Завершение</th>
              </tr>
            </thead>
            <tbody>
              {instances.map((item) => (
                <tr key={item.id_process}>
                  <td>{item.id_process}</td>
                  <td>
                    <Link to={`/requests/${item.request_id}`}>
                      #{item.request_id} {item.document_type}
                    </Link>
                  </td>
                  <td>{item.template_name}</td>
                  <td>{item.current_state}</td>
                  <td>{item.positions}</td>
                  <td>{formatDateTime(item.d_beg)}</td>
                  <td>{item.d_end ? formatDateTime(item.d_end) : "—"}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
    </section>
  );
}
