import { ChevronLeft, ChevronRight, RefreshCw, Search } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { api } from "../api/client";
import { formatDateTime, roleLabels } from "../data/catalogs";

const entityTypes = ["document_request", "registration_request", "user", "order"];

export default function LogsPage() {
  const [logs, setLogs] = useState([]);
  const [total, setTotal] = useState(0);
  const [error, setError] = useState("");
  const [filters, setFilters] = useState({
    search: "",
    user: "",
    role: "",
    entity_type: "",
    date_from: "",
    date_to: "",
    sort: "desc",
    page: 1,
    page_size: 20,
  });

  const pageCount = useMemo(() => Math.max(1, Math.ceil(total / filters.page_size)), [total, filters.page_size]);

  function updateFilter(name, value) {
    setFilters((current) => ({ ...current, [name]: value, page: name === "page" ? value : 1 }));
  }

  async function load() {
    setError("");
    try {
      const params = new URLSearchParams();
      Object.entries(filters).forEach(([key, value]) => {
        if (value !== "" && value !== null && value !== undefined) params.set(key, value);
      });
      const data = await api.get(`/action-logs?${params.toString()}`);
      setLogs(data.items || []);
      setTotal(data.total || 0);
    } catch (err) {
      setError(err.message);
    }
  }

  useEffect(() => {
    load();
  }, [filters]);

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>Журнал действий</h2>
          <p>Поиск, фильтры и сортировка событий системы</p>
        </div>
        <button className="secondary-button" onClick={load}>
          <RefreshCw size={17} />
          Обновить
        </button>
      </div>

      {error && <div className="alert error">{error}</div>}

      <div className="card filters-card">
        <label className="span-2">
          Поиск по действию
          <div className="input-with-icon">
            <Search size={17} />
            <input value={filters.search} onChange={(event) => updateFilter("search", event.target.value)} placeholder="Например: Скачан документ" />
          </div>
        </label>
        <label>
          Пользователь
          <input value={filters.user} onChange={(event) => updateFilter("user", event.target.value)} placeholder="Email или ID" />
        </label>
        <label>
          Роль
          <select value={filters.role} onChange={(event) => updateFilter("role", event.target.value)}>
            <option value="">Все роли</option>
            {Object.entries(roleLabels).map(([code, label]) => (
              <option value={code} key={code}>
                {label}
              </option>
            ))}
          </select>
        </label>
        <label>
          Тип объекта
          <select value={filters.entity_type} onChange={(event) => updateFilter("entity_type", event.target.value)}>
            <option value="">Все типы</option>
            {entityTypes.map((item) => (
              <option value={item} key={item}>
                {item}
              </option>
            ))}
          </select>
        </label>
        <label>
          Дата от
          <input type="date" value={filters.date_from} onChange={(event) => updateFilter("date_from", event.target.value)} />
        </label>
        <label>
          Дата до
          <input type="date" value={filters.date_to} onChange={(event) => updateFilter("date_to", event.target.value)} />
        </label>
        <label>
          Сортировка
          <select value={filters.sort} onChange={(event) => updateFilter("sort", event.target.value)}>
            <option value="desc">Сначала новые</option>
            <option value="asc">Сначала старые</option>
          </select>
        </label>
      </div>

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Дата и время</th>
              <th>Пользователь</th>
              <th>Роль</th>
              <th>Действие</th>
              <th>Тип объекта</th>
              <th>ID</th>
            </tr>
          </thead>
          <tbody>
            {logs.map((item) => (
              <tr key={item.id}>
                <td>{formatDateTime(item.created_at)}</td>
                <td>{item.user_email || item.user_id || "—"}</td>
                <td>{roleLabels[item.user_role] || item.user_role || "—"}</td>
                <td>{item.action}</td>
                <td>{item.entity_type}</td>
                <td>{item.entity_id || "—"}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div className="pagination">
        <span>
          Страница {filters.page} из {pageCount} · записей: {total}
        </span>
        <div className="button-row">
          <button className="secondary-button" disabled={filters.page <= 1} onClick={() => updateFilter("page", filters.page - 1)}>
            <ChevronLeft size={17} />
            Назад
          </button>
          <button className="secondary-button" disabled={filters.page >= pageCount} onClick={() => updateFilter("page", filters.page + 1)}>
            Вперед
            <ChevronRight size={17} />
          </button>
        </div>
      </div>
    </section>
  );
}
