export const roleLabels = {
  employee: "Сотрудник",
  hr: "Кадры",
  manager: "Руководитель",
  admin: "Администратор",
};

export const requestStatuses = [
  "Черновик",
  "Отправлена",
  "На проверке у кадрового отдела",
  "Возвращена на доработку",
  "На утверждении у руководителя",
  "Утверждена",
  "Отклонена",
  "Завершена",
  "Включена в сводный приказ",
  "Формирование состава",
];

export const statusClass = {
  Черновик: "status-muted",
  Отправлена: "status-blue",
  "На проверке у кадрового отдела": "status-cyan",
  "Возвращена на доработку": "status-orange",
  "На утверждении у руководителя": "status-violet",
  Утверждена: "status-green",
  Отклонена: "status-red",
  Завершена: "status-slate",
  "Включена в сводный приказ": "status-violet",
  "Формирование состава": "status-muted",
};

export const fieldLabels = {
  start_date: "Дата начала",
  end_date: "Дата окончания",
  days_count: "Количество календарных дней",
  vacation_type: "Вид отпуска",
  reason: "Причина / Основание",
  sick_start_date: "Дата начала нетрудоспособности",
  sick_end_date: "Дата окончания нетрудоспособности",
  attached_file_name: "Прикрепленный файл",
  dismissal_date: "Дата увольнения",
  current_position: "Текущая должность",
  current_department: "Текущее подразделение",
  new_position: "Новая должность",
  new_department: "Новое подразделение",
  transfer_date: "Дата перевода",
  data_type: "Тип изменяемых данных",
  old_value: "Прежнее значение",
  new_value: "Новое значение",
  order_number: "Номер приказа",
  order_date: "Дата приказа",
  order_title: "Заголовок приказа",
  order_basis: "Основание приказа",
  order_content: "Содержание приказа",
  content: "Содержание приказа",
  responsible_person: "Ответственное лицо",
};

export function fieldLabel(name) {
  return fieldLabels[name] || name;
}

export function formatDate(value) {
  if (!value) return "—";
  return new Intl.DateTimeFormat("ru-RU").format(new Date(value));
}

export function formatDateTime(value) {
  if (!value) return "—";
  return new Intl.DateTimeFormat("ru-RU", { dateStyle: "short", timeStyle: "short" }).format(new Date(value));
}

export function fullName(employee) {
  if (!employee) return "—";
  return employee.full_name || [employee.last_name, employee.first_name, employee.middle_name].filter(Boolean).join(" ");
}

export function fieldsToObject(fields = []) {
  return fields.reduce((acc, field) => {
    acc[field.field_name] = field.field_value;
    return acc;
  }, {});
}
