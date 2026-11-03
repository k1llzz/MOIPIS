import { BookOpen, RefreshCw } from "lucide-react";
import { useEffect, useState } from "react";
import { api } from "../api/client";
import StatusBadge from "../components/StatusBadge";
import { roleLabels } from "../data/catalogs";

export default function DictionariesPage() {
  const [documentTypes, setDocumentTypes] = useState([]);
  const [statuses, setStatuses] = useState(null);
  const [roles, setRoles] = useState([]);
  const [error, setError] = useState("");

  async function load() {
    setError("");
    try {
      const [typesData, statusesData, rolesData] = await Promise.all([
        api.get("/document-types"),
        api.get("/dictionaries/statuses"),
        api.get("/dictionaries/roles"),
      ]);
      setDocumentTypes(typesData);
      setStatuses(statusesData);
      setRoles(rolesData);
    } catch (err) {
      setError(err.message);
    }
  }

  useEffect(() => {
    load();
  }, []);

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>Справочники</h2>
          <p>Типы документов, роли и статусы кадрового процесса</p>
        </div>
        <button className="secondary-button" onClick={load}>
          <RefreshCw size={17} />
          Обновить
        </button>
      </div>

      {error && <div className="alert error">{error}</div>}

      <div className="dictionary-grid">
        <div className="card">
          <div className="card-header">
            <h3>
              <BookOpen size={20} />
              Типы документов
            </h3>
          </div>
          <div className="cards-list flat">
            {documentTypes.map((item) => (
              <article className="dictionary-item" key={item.id}>
                <strong>{item.name}</strong>
                <span>{item.description}</span>
                <small>{item.requires_file ? "Требуется файл" : "Файл не обязателен"}</small>
              </article>
            ))}
          </div>
        </div>

        <div className="card">
          <div className="card-header">
            <h3>Статусы</h3>
          </div>
          <div className="status-cloud">
            {statuses?.request_statuses?.map((status) => (
              <StatusBadge status={status} key={status} />
            ))}
          </div>
        </div>

        <div className="card">
          <div className="card-header">
            <h3>Роли</h3>
          </div>
          <div className="field-list">
            {roles.map((role) => (
              <div key={role.id}>
                <span>{role.name}</span>
                <strong>{role.label || roleLabels[role.name]}</strong>
              </div>
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}

