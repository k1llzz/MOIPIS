import {
  ClipboardList,
  FilePlus2,
  GitBranch,
  Home,
  LayoutDashboard,
  LogOut,
  NotebookTabs,
  ScrollText,
  Settings,
  ShieldCheck,
  UserRound,
  UserCog,
  UserPlus,
  Users,
} from "lucide-react";
import { Link, Outlet, useLocation, useNavigate } from "react-router-dom";
import { roleLabels } from "../data/catalogs";
import { useAuth } from "../hooks/useAuth";

const navItems = {
  employee: [
    { to: "/", label: "Панель", icon: LayoutDashboard },
    { to: "/profile", label: "Личный кабинет", icon: UserRound },
    { to: "/requests", label: "Мои заявки", icon: ClipboardList },
    { to: "/requests/new", label: "Создать заявку", icon: FilePlus2 },
  ],
  hr: [
    { to: "/", label: "Панель", icon: LayoutDashboard },
    { to: "/profile", label: "Личный кабинет", icon: UserRound },
    { to: "/requests/new", label: "Создать заявку", icon: FilePlus2 },
    { to: "/hr/review", label: "Проверка заявок", icon: ClipboardList },
    { to: "/hr/registration/new", label: "Регистрация", icon: UserPlus },
    { to: "/requests", label: "Все заявки", icon: NotebookTabs },
    { to: "/processes", label: "Процессы", icon: GitBranch },
  ],
  manager: [
    { to: "/", label: "Панель", icon: LayoutDashboard },
    { to: "/profile", label: "Личный кабинет", icon: UserRound },
    { to: "/requests/new", label: "Создать заявку", icon: FilePlus2 },
    { to: "/manager/approvals", label: "Утверждение", icon: ShieldCheck },
    { to: "/requests", label: "Заявки", icon: ClipboardList },
  ],
  admin: [
    { to: "/", label: "Панель", icon: LayoutDashboard },
    { to: "/profile", label: "Личный кабинет", icon: UserRound },
    { to: "/requests/new", label: "Создать заявку", icon: FilePlus2 },
    { to: "/admin/registration", label: "Регистрация", icon: UserPlus },
    { to: "/admin/users", label: "Пользователи", icon: Users },
    { to: "/admin/logs", label: "Журнал", icon: ScrollText },
    { to: "/admin/dictionaries", label: "Справочники", icon: Settings },
    { to: "/processes", label: "Процессы", icon: GitBranch },
  ],
};

export default function Layout() {
  const { user, role, logout } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const items = navItems[role] || navItems.employee;

  function isNavItemActive(to) {
    if (to === "/") return location.pathname === "/";
    if (to === "/requests") return location.pathname === "/requests" || /^\/requests\/\d+$/.test(location.pathname);
    return location.pathname === to;
  }

  function handleLogout() {
    logout();
    navigate("/login");
  }

  return (
    <div className="app-shell">
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-mark">ВЛК</div>
          <div>
            <div className="brand-title">ВЛК-ОЙЛ</div>
            <div className="brand-subtitle">Кадровые документы</div>
          </div>
        </div>

        <nav className="nav-list">
          {items.map((item) => {
            const Icon = item.icon;
            return (
              <Link key={item.to} to={item.to} className={`nav-item ${isNavItemActive(item.to) ? "active" : ""}`}>
                <Icon size={18} />
                <span>{item.label}</span>
              </Link>
            );
          })}
        </nav>

        <div className="sidebar-footer">
          <div className="user-card">
            <UserCog size={18} />
            <div>
              <div className="user-email">{user?.email}</div>
              <div className="user-role">{roleLabels[role]}</div>
            </div>
          </div>
          <button className="icon-text-button ghost" onClick={handleLogout}>
            <LogOut size={17} />
            Выйти
          </button>
        </div>
      </aside>

      <main className="main">
        <header className="topbar">
          <div className="breadcrumb">
            <Home size={16} />
            <span>Система кадрового документооборота</span>
          </div>
          <div className="topbar-profile">{user?.employee?.full_name || user?.email}</div>
        </header>
        <Outlet />
      </main>
    </div>
  );
}
