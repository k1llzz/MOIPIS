import { Navigate, Route, Routes } from "react-router-dom";
import Layout from "./components/Layout";
import AdminDashboard from "./pages/AdminDashboard";
import Dashboard from "./pages/Dashboard";
import DictionariesPage from "./pages/DictionariesPage";
import LogsPage from "./pages/LogsPage";
import LoginPage from "./pages/LoginPage";
import NewRegistrationRequestPage from "./pages/NewRegistrationRequestPage";
import NewRequestPage from "./pages/NewRequestPage";
import ProcessesPage from "./pages/ProcessesPage";
import ProfilePage from "./pages/ProfilePage";
import RegistrationRequestsPage from "./pages/RegistrationRequestsPage";
import RequestDetailsPage from "./pages/RequestDetailsPage";
import RequestsPage from "./pages/RequestsPage";
import UsersPage from "./pages/UsersPage";
import { useAuth } from "./hooks/useAuth";

function RequireAuth({ children, roles }) {
  const { isAuthenticated, role } = useAuth();
  if (!isAuthenticated) return <Navigate to="/login" replace />;
  if (roles && !roles.includes(role)) return <Navigate to="/" replace />;
  return children;
}

function RoleDashboard() {
  const { role } = useAuth();
  if (role === "admin") return <AdminDashboard />;
  return <Dashboard />;
}

export default function App() {
  return (
    <Routes>
      <Route path="/login" element={<LoginPage />} />
      <Route
        element={
          <RequireAuth>
            <Layout />
          </RequireAuth>
        }
      >
        <Route index element={<RoleDashboard />} />
        <Route path="/profile" element={<ProfilePage />} />
        <Route path="/requests" element={<RequestsPage />} />
        <Route
          path="/requests/new"
          element={
            <RequireAuth roles={["employee", "hr", "manager", "admin"]}>
              <NewRequestPage />
            </RequireAuth>
          }
        />
        <Route path="/requests/:id" element={<RequestDetailsPage />} />
        <Route
          path="/hr/review"
          element={
            <RequireAuth roles={["hr", "admin"]}>
              <RequestsPage mode="hr" />
            </RequireAuth>
          }
        />
        <Route
          path="/hr/registration/new"
          element={
            <RequireAuth roles={["hr"]}>
              <NewRegistrationRequestPage />
            </RequireAuth>
          }
        />
        <Route
          path="/manager/approvals"
          element={
            <RequireAuth roles={["manager", "admin"]}>
              <RequestsPage mode="manager" />
            </RequireAuth>
          }
        />
        <Route
          path="/admin/registration"
          element={
            <RequireAuth roles={["admin"]}>
              <RegistrationRequestsPage />
            </RequireAuth>
          }
        />
        <Route
          path="/admin/users"
          element={
            <RequireAuth roles={["admin"]}>
              <UsersPage />
            </RequireAuth>
          }
        />
        <Route
          path="/admin/logs"
          element={
            <RequireAuth roles={["admin"]}>
              <LogsPage />
            </RequireAuth>
          }
        />
        <Route
          path="/admin/dictionaries"
          element={
            <RequireAuth roles={["admin"]}>
              <DictionariesPage />
            </RequireAuth>
          }
        />
        <Route
          path="/processes"
          element={
            <RequireAuth roles={["hr", "admin"]}>
              <ProcessesPage />
            </RequireAuth>
          }
        />
      </Route>
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}
