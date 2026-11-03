export default function EmptyState({ title = "Нет данных", action = null }) {
  return (
    <div className="empty-state">
      <div className="empty-title">{title}</div>
      {action}
    </div>
  );
}

