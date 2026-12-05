export const allowedFileExtensions = [".pdf", ".doc", ".docx", ".jpg", ".jpeg", ".png"];
export const maxFileSize = 10 * 1024 * 1024;

function isBlank(value) {
  return value === undefined || value === null || String(value).trim() === "";
}

function parseDate(value) {
  if (isBlank(value)) return null;
  const date = new Date(`${value}T00:00:00`);
  return Number.isNaN(date.getTime()) ? null : date;
}

export function validateFile(file, required = false) {
  if (!file) return required ? "Прикрепите файл" : "";
  const lowerName = file.name.toLowerCase();
  if (!allowedFileExtensions.some((extension) => lowerName.endsWith(extension))) {
    return "Разрешены только PDF, DOC, DOCX, JPG, JPEG, PNG";
  }
  if (file.size > maxFileSize) return "Размер файла не должен превышать 10 МБ";
  return "";
}

export function validateRequestForm(documentType, fields, file = null) {
  const errors = {};
  if (!documentType) return errors;

  for (const field of documentType.fields || []) {
    if (field.required && isBlank(fields[field.name])) errors[field.name] = "Поле обязательно";
  }

  const requireDate = (name) => {
    if (errors[name]) return null;
    const date = parseDate(fields[name]);
    if (!date) errors[name] = "Введите корректную дату";
    return date;
  };

  const checkPeriod = (startName, endName) => {
    const start = requireDate(startName);
    const end = requireDate(endName);
    if (start && end && end < start) errors[endName] = "Дата окончания не может быть раньше даты начала";
  };

  const requirePositive = (name) => {
    if (errors[name]) return;
    if (Number(fields[name]) <= 0) errors[name] = "Значение должно быть положительным";
  };

  if (["scheduled_vacation", "unscheduled_vacation", "unpaid_vacation"].includes(documentType.code)) {
    checkPeriod("start_date", "end_date");
    requirePositive("days_count");
    if (!errors.days_count && Number(fields.days_count) > 365) errors.days_count = "Не более 365 календарных дней";
  }

  if (documentType.code === "sick_leave") {
    checkPeriod("sick_start_date", "sick_end_date");
    const fileError = validateFile(file, true);
    if (fileError) errors.attached_file = fileError;
  }

  if (documentType.code === "dismissal") requireDate("dismissal_date");
  if (documentType.code === "transfer") {
    requireDate("transfer_date");
    const currentPosition = String(fields.current_position || "").trim();
    const currentDepartment = String(fields.current_department || "").trim();
    const newPosition = String(fields.new_position || "").trim();
    const newDepartment = String(fields.new_department || "").trim();
    if (currentPosition && currentDepartment && newPosition && newDepartment && currentPosition === newPosition && currentDepartment === newDepartment) {
      errors.new_position = "Новая должность или подразделение должны отличаться от текущих";
    }
  }

  if (documentType.code === "personal_data_change") {
    const oldValue = String(fields.old_value || "").trim();
    const newValue = String(fields.new_value || "").trim();
    if (oldValue && newValue && oldValue === newValue) errors.new_value = "Новое значение должно отличаться от прежнего";
  }

  for (const [key, value] of Object.entries(fields)) {
    if (typeof value === "string" && value.length > 0 && value.trim() === "") errors[key] = "Поле не должно состоять только из пробелов";
  }

  return errors;
}

export function validateRegistrationForm(form) {
  const errors = {};
  const namePattern = /^[A-Za-zА-Яа-яЁё\s-]+$/;
  for (const key of ["last_name", "first_name"]) {
    if (isBlank(form[key])) errors[key] = "Поле обязательно";
    else if (!namePattern.test(form[key].trim())) errors[key] = "Допустимы только буквы, пробелы и дефисы";
  }
  if (form.middle_name && !namePattern.test(form.middle_name.trim())) errors.middle_name = "Допустимы только буквы, пробелы и дефисы";
  for (const key of ["position", "department", "email"]) {
    if (isBlank(form[key])) errors[key] = "Поле обязательно";
  }
  if (form.phone && !/^\+?[0-9\s()-]{7,20}$/.test(form.phone.trim())) errors.phone = "Введите корректный телефон";
  return errors;
}
