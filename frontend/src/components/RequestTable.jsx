import { Link } from "react-router-dom";
import { formatDateTime, fullName } from "../data/catalogs";
import EmptyState from "./EmptyState";
import StatusBadge from "./StatusBadge";

export default function RequestTable({ requests, emptyTitle = "Заявок пока нет" }) {
  if (!requests?.length) return <EmptyState title={emptyTitle} />;

  return (
    <div className="table-wrap">
      <table className="data-table">
        <thead>
          <tr>
            <th>№</th>
            <th>Тип документа</th>
            <th>Сотрудник</th>
            <th>Статус</th>
            <th>Обновлена</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          {requests.map((item) => (
            <tr key={item.id}>
              <td>#{item.id}</td>
              <td>{item.document_type?.name}</td>
              <td>{fullName(item.employee)}</td>
              <td>
                <StatusBadge status={item.status} />
              </td>
              <td>{formatDateTime(item.updated_at)}</td>
              <td className="align-right">
                <Link className="table-link" to={`/requests/${item.id}`}>
                  Открыть
                </Link>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

