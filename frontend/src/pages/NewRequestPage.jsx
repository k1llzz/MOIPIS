import { FilePlus2, Send, Save } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import { api } from "../api/client";
import { fullName } from "../data/catalogs";
import { validateFile, validateRequestForm } from "../data/validation";
import { useAuth } from "../hooks/useAuth";

export default function NewRequestPage() {
  const { user } = useAuth();
  const navigate = useNavigate();
  const [documentTypes, setDocumentTypes] = useState([]);
  const [selectedTypeId, setSelectedTypeId] = useState("");
  const [fields, setFields] = useState({});
  const [file, setFile] = useState(null);
  const [comment, setComment] = useState("");
  const [error, setError] = useState("");
  const [fieldErrors, setFieldErrors] = useState({});
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    api
      .get("/document-types")
      .then((data) => {
        setDocumentTypes(data);
        if (data[0]) setSelectedTypeId(String(data[0].id));
      })
      .catch((err) => setError(err.message));
  }, []);

  const selectedType = useMemo(
    () => documentTypes.find((item) => String(item.id) === String(selectedTypeId)),
    [documentTypes, selectedTypeId],
  );

  useEffect(() => {
    if (selectedType?.code === "transfer") {
      setFields((current) => ({
        current_position: user?.employee?.position || "",
        current_department: user?.employee?.department || "",
        ...current,
      }));
    }
  }, [selectedType?.code, user?.employee?.department, user?.employee?.position]);

  useEffect(() => {
    if (!["scheduled_vacation", "unscheduled_vacation", "unpaid_vacation"].includes(selectedType?.code)) return;
    const startDate = fields.start_date ? new Date(`${fields.start_date}T00:00:00`) : null;
    const endDate = fields.end_date ? new Date(`${fields.end_date}T00:00:00`) : null;
    if (!startDate || !endDate || Number.isNaN(startDate.getTime()) || Number.isNaN(endDate.getTime()) || endDate < startDate) return;

    const millisecondsInDay = 24 * 60 * 60 * 1000;
    const daysCount = Math.floor((endDate - startDate) / millisecondsInDay) + 1;
    setFields((current) => (String(current.days_count || "") === String(daysCount) ? current : { ...current, days_count: daysCount }));
    setFieldErrors((current) => ({ ...current, days_count: "" }));
  }, [fields.start_date, fields.end_date, selectedType?.code]);

  function handleFieldChange(name, value) {
    setFields((current) => ({ ...current, [name]: value }));
    setFieldErrors((current) => ({ ...current, [name]: "" }));
  }

  async function handleSubmit(status) {
    if (!selectedType) return;
    const validationErrors = validateRequestForm(selectedType, fields, file);
    setFieldErrors(validationErrors);
    if (Object.keys(validationErrors).length > 0) {
      setError("Проверьте корректность заполнения формы");
      return;
    }

    setLoading(true);
    setError("");
    try {
      const created = await api.post("/document-requests", {
        document_type_id: Number(selectedTypeId),
        fields,
        status: selectedType.requires_file && status === "Отправлена" ? "Черновик" : status,
        comment,
      });
      if (file) {
        const formData = new FormData();
        formData.append("file", file);
        await api.upload(`/document-requests/${created.id}/files`, formData);
      }
      if (selectedType.requires_file && status === "Отправлена") {
        await api.post(`/document-requests/${created.id}/submit`, {});
      }
      navigate(`/requests/${created.id}`);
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
          <h2>Создание кадровой заявки</h2>
          <p>Постоянные сведения сотрудника подставляются из базы данных</p>
        </div>
      </div>

      <div className="split-layout">
        <aside className="card compact-card">
          <div className="card-header">
            <h3>Сотрудник</h3>
          </div>
          <div className="info-list">
            <span>ФИО</span>
            <strong>{fullName(user?.employee)}</strong>
            <span>Должность</span>
            <strong>{user?.employee?.position || "—"}</strong>
            <span>Подразделение</span>
            <strong>{user?.employee?.department || "—"}</strong>
          </div>
        </aside>

        <form className="card form" onSubmit={(event) => event.preventDefault()}>
          <div className="card-header">
            <h3>
              <FilePlus2 size={20} />
              Форма документа
            </h3>
          </div>

          {error && <div className="alert error">{error}</div>}

          <label>
            Тип кадрового документа
            <select
              value={selectedTypeId}
              onChange={(event) => {
                setSelectedTypeId(event.target.value);
                setFields({});
                setFile(null);
              }}
            >
              {documentTypes
                .filter((item) => item.code !== "summary_order" || ["hr", "admin"].includes(user?.role?.name))
                .map((item) => (
                <option value={item.id} key={item.id}>
                  {item.name}
                </option>
              ))}
            </select>
          </label>

          <div className="form-grid">
            {selectedType?.fields?.map((field) => (
              <label key={field.name} className={field.type === "textarea" ? "span-2" : ""}>
                {field.label}
                {field.type === "textarea" ? (
                  <>
                    <textarea
                      value={fields[field.name] || ""}
                      required={field.required}
                      onChange={(event) => handleFieldChange(field.name, event.target.value)}
                    />
                    {fieldErrors[field.name] && <span className="field-error">{fieldErrors[field.name]}</span>}
                  </>
                ) : (
                  <>
                    <input
                      type={field.type}
                      value={fields[field.name] || ""}
                      required={field.required}
                      readOnly={field.name === "days_count"}
                      onChange={(event) => handleFieldChange(field.name, event.target.value)}
                    />
                    {fieldErrors[field.name] && <span className="field-error">{fieldErrors[field.name]}</span>}
                  </>
                )}
              </label>
            ))}
          </div>

          {selectedType?.requires_file && (
            <label>
              Прикрепленный файл
              <input
                type="file"
                accept=".pdf,.doc,.docx,.jpg,.jpeg,.png"
                onChange={(event) => {
                  const nextFile = event.target.files?.[0] || null;
                  setFile(nextFile);
                  setFieldErrors((current) => ({ ...current, attached_file: validateFile(nextFile, selectedType?.requires_file) }));
                }}
              />
              {fieldErrors.attached_file && <span className="field-error">{fieldErrors.attached_file}</span>}
            </label>
          )}

          <label>
            Комментарий
            <textarea value={comment} onChange={(event) => setComment(event.target.value)} />
          </label>

          <div className="button-row">
            <button className="secondary-button" type="button" disabled={loading} onClick={() => handleSubmit("Черновик")}>
              <Save size={17} />
              Сохранить
            </button>
            <button className="primary-button" type="button" disabled={loading} onClick={() => handleSubmit("Отправлена")}>
              <Send size={17} />
              Отправить
            </button>
          </div>
        </form>
      </div>
    </section>
  );
}
