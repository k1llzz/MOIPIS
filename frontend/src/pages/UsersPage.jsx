import { RefreshCw, Save } from "lucide-react";
import { useEffect, useState } from "react";
import { api } from "../api/client";
import { formatDateTime, fullName, roleLabels } from "../data/catalogs";

export default function UsersPage() {
  const [users, setUsers] = useState([]);
  const [updates, setUpdates] = useState({});
  const [error, setError] = useState("");
  const [success, setSuccess] = useState("");

  async function load() {
    setError("");
    try {
      setUsers(await api.get("/users"));
    } catch (err) {
      setError(err.message);
    }
  }

  useEffect(() => {
    load();
  }, []);

  function update(id, name, value) {
    setUpdates((current) => ({ ...current, [id]: { ...current[id], [name]: value } }));
  }

  async function save(user) {
    setError("");
    setSuccess("");
    try {
      const patch = updates[user.id] || {};
      await api.patch(`/users/${user.id}`, {
        role_name: patch.role_name || user.role.name,
        is_active: patch.is_active === undefined ? user.is_active : patch.is_active,
      });
      setSuccess("Пользователь обновлен");
      await load();
    } catch (err) {
      setError(err.message);
    }
  }

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>Управление пользователями</h2>
          <p>Назначение ролей и блокировка учетных записей</p>
        </div>
        <button className="secondary-button" onClick={load}>
          <RefreshCw size={17} />
          Обновить
        </button>
      </div>

      {error && <div className="alert error">{error}</div>}
      {success && <div className="alert success">{success}</div>}

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Email</th>
              <th>Сотрудник</th>
              <th>Роль</th>
              <th>Активен</th>
              <th>Создан</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            {users.map((item) => (
              <tr key={item.id}>
                <td>{item.email}</td>
                <td>{fullName(item.employee)}</td>
                <td>
                  <select value={updates[item.id]?.role_name || item.role.name} onChange={(event) => update(item.id, "role_name", event.target.value)}>
                    {Object.entries(roleLabels).map(([code, label]) => (
                      <option value={code} key={code}>
                        {label}
                      </option>
                    ))}
                  </select>
                </td>
                <td>
                  <label className="checkbox-row">
                    <input
                      type="checkbox"
                      checked={updates[item.id]?.is_active ?? item.is_active}
                      onChange={(event) => update(item.id, "is_active", event.target.checked)}
                    />
                    Да
                  </label>
                </td>
                <td>{formatDateTime(item.created_at)}</td>
                <td className="align-right">
                  <button className="secondary-button" onClick={() => save(item)}>
                    <Save size={16} />
                    Сохранить
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}

