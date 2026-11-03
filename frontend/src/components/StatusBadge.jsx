import { statusClass } from "../data/catalogs";

export default function StatusBadge({ status }) {
  return <span className={`status-badge ${statusClass[status] || "status-muted"}`}>{status}</span>;
}

