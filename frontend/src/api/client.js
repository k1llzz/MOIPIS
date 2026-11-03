const API_BASE_URL = import.meta.env.VITE_API_URL || "http://localhost:8000/api";

function getToken() {
  return localStorage.getItem("vlk_oil_token");
}

function normalizeError(payload, fallback) {
  if (!payload) return fallback;
  if (typeof payload.detail === "string") return payload.detail;
  if (Array.isArray(payload.detail)) return payload.detail.map((item) => item.msg).join("; ");
  if (payload.detail && typeof payload.detail === "object") return payload.detail;
  return fallback;
}

async function request(path, options = {}) {
  const token = getToken();
  const headers = new Headers(options.headers || {});
  const isFormData = options.body instanceof FormData;

  if (token) headers.set("Authorization", `Bearer ${token}`);
  if (!isFormData && options.body !== undefined) headers.set("Content-Type", "application/json");

  const response = await fetch(`${API_BASE_URL}${path}`, {
    ...options,
    headers,
    body: isFormData || options.body === undefined ? options.body : JSON.stringify(options.body),
  });

  const contentType = response.headers.get("content-type") || "";
  if (!response.ok) {
    let payload = null;
    if (contentType.includes("application/json")) payload = await response.json();
    const normalized = normalizeError(payload, "Ошибка выполнения запроса");
    const error = new Error(typeof normalized === "string" ? normalized : "Проверьте корректность заполнения формы");
    if (normalized && typeof normalized === "object") error.fieldErrors = normalized;
    throw error;
  }

  if (response.status === 204) return null;
  if (contentType.includes("application/json")) return response.json();
  return response.blob();
}

async function download(path, filename) {
  const blob = await request(path);
  const url = window.URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  window.URL.revokeObjectURL(url);
}

export const api = {
  baseUrl: API_BASE_URL,
  get: (path) => request(path),
  post: (path, body) => request(path, { method: "POST", body }),
  patch: (path, body) => request(path, { method: "PATCH", body }),
  upload: (path, formData) => request(path, { method: "POST", body: formData }),
  download,
};
