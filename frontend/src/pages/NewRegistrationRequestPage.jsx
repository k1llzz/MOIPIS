import { Send, UserPlus } from "lucide-react";
import { useState } from "react";
import { useNavigate } from "react-router-dom";
import { api } from "../api/client";
import { roleLabels } from "../data/catalogs";
import { validateRegistrationForm } from "../data/validation";

const initialForm = {
  last_name: "",
  first_name: "",
  middle_name: "",
  position: "",
  department: "",
  email: "",
  phone: "",
  requested_role: "employee",
  comment: "",
};

export default function NewRegistrationRequestPage() {
  const navigate = useNavigate();
  const [form, setForm] = useState(initialForm);
  const [error, setError] = useState("");
  const [fieldErrors, setFieldErrors] = useState({});
  const [loading, setLoading] = useState(false);

  function update(name, value) {
    setForm((current) => ({ ...current, [name]: value }));
    setFieldErrors((current) => ({ ...current, [name]: "" }));
  }

  async function handleSubmit(event) {
    event.preventDefault();
    const validationErrors = validateRegistrationForm(form);
    setFieldErrors(validationErrors);
    if (Object.keys(validationErrors).length) {
      setError("Проверьте корректность заполнения формы");
      return;
    }
    setLoading(true);
    setError("");
    try {
      await api.post("/registration-requests", form);
      navigate("/requests");
    } catch (err) {
      if (err.fieldErrors) setFieldErrors(err.fieldErrors);
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }

  return (
    <section className="page">
      <div className="page-header">
        <div>
          <h2>Заявка на регистрацию пользователя</h2>
          <p>Новая учетная запись создается только после рассмотрения администратором</p>
        </div>
      </div>

      <form className="card form" onSubmit={handleSubmit}>
        <div className="card-header">
          <h3>
            <UserPlus size={20} />
            Данные сотрудника
          </h3>
        </div>
        {error && <div className="alert error">{error}</div>}

        <div className="form-grid">
          <label>
            Фамилия
            <input value={form.last_name} onChange={(event) => update("last_name", event.target.value)} required />
            {fieldErrors.last_name && <span className="field-error">{fieldErrors.last_name}</span>}
          </label>
          <label>
            Имя
            <input value={form.first_name} onChange={(event) => update("first_name", event.target.value)} required />
            {fieldErrors.first_name && <span className="field-error">{fieldErrors.first_name}</span>}
          </label>
          <label>
            Отчество
            <input value={form.middle_name} onChange={(event) => update("middle_name", event.target.value)} />
            {fieldErrors.middle_name && <span className="field-error">{fieldErrors.middle_name}</span>}
          </label>
          <label>
            Должность
            <input value={form.position} onChange={(event) => update("position", event.target.value)} required />
            {fieldErrors.position && <span className="field-error">{fieldErrors.position}</span>}
          </label>
          <label>
            Подразделение
            <input value={form.department} onChange={(event) => update("department", event.target.value)} required />
            {fieldErrors.department && <span className="field-error">{fieldErrors.department}</span>}
          </label>
          <label>
            Email
            <input type="email" value={form.email} onChange={(event) => update("email", event.target.value)} required />
            {fieldErrors.email && <span className="field-error">{fieldErrors.email}</span>}
          </label>
          <label>
            Телефон
            <input value={form.phone} onChange={(event) => update("phone", event.target.value)} />
            {fieldErrors.phone && <span className="field-error">{fieldErrors.phone}</span>}
          </label>
          <label>
            Роль
            <select value={form.requested_role} onChange={(event) => update("requested_role", event.target.value)}>
              {Object.entries(roleLabels).map(([code, label]) => (
                <option value={code} key={code}>
                  {label}
                </option>
              ))}
            </select>
          </label>
        </div>
        <label>
          Комментарий
          <textarea value={form.comment} onChange={(event) => update("comment", event.target.value)} />
        </label>
        <div className="button-row">
          <button className="primary-button" disabled={loading}>
            <Send size={17} />
            Отправить администратору
          </button>
        </div>
      </form>
    </section>
  );
}
