import { createContext, useContext, useMemo, useState } from "react";
import { api } from "../api/client";

const AuthContext = createContext(null);

export function AuthProvider({ children }) {
  const [token, setToken] = useState(() => localStorage.getItem("vlk_oil_token"));
  const [user, setUser] = useState(() => {
    const stored = localStorage.getItem("vlk_oil_user");
    return stored ? JSON.parse(stored) : null;
  });

  async function login(email, password) {
    const payload = await api.post("/auth/login", { email, password });
    localStorage.setItem("vlk_oil_token", payload.access_token);
    localStorage.setItem("vlk_oil_user", JSON.stringify(payload.user));
    setToken(payload.access_token);
    setUser(payload.user);
    return payload.user;
  }

  function logout() {
    localStorage.removeItem("vlk_oil_token");
    localStorage.removeItem("vlk_oil_user");
    setToken(null);
    setUser(null);
  }

  async function refreshUser() {
    if (!token) return null;
    const current = await api.get("/auth/me");
    localStorage.setItem("vlk_oil_user", JSON.stringify(current));
    setUser(current);
    return current;
  }

  const value = useMemo(
    () => ({ token, user, role: user?.role?.name, login, logout, refreshUser, isAuthenticated: Boolean(token && user) }),
    [token, user],
  );

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth() {
  const context = useContext(AuthContext);
  if (!context) throw new Error("useAuth must be used inside AuthProvider");
  return context;
}

