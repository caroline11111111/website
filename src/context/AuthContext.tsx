import React, { createContext, useContext, useEffect, useState } from 'react';
import type { Session, User } from '@supabase/supabase-js';
import { supabase } from '../lib/supabase';

export interface UserAccount {
  id: string;
  name: string;
  email: string;
  whatsapp: string;
  phone?: string;
  address?: string;
}

interface AuthContextType {
  user: UserAccount | null;
  session: Session | null;
  login: (email: string, pass: string) => Promise<void>;
  register: (name: string, email: string, pass: string, phone: string, address?: string) => Promise<void>;
  logout: () => Promise<void>;
  isAuthenticated: boolean;
  loading: boolean;
}

const AuthContext = createContext<AuthContextType | undefined>(undefined);

function mapUser(user: User | null): UserAccount | null {
  if (!user) return null;
  return {
    id: user.id,
    name: user.user_metadata?.full_name || user.user_metadata?.name || '',
    email: user.email || '',
    whatsapp: user.user_metadata?.phone || '',
    phone: user.user_metadata?.phone || '',
    address: user.user_metadata?.address || '',
  };
}

async function rejectAdminAccount(): Promise<boolean> {
  const { data, error } = await supabase.rpc('get_my_admin_access');
  if (error) {
    // A temporary admin-lookup/RPC failure must not destroy a valid customer session.
    // Storefront data remains protected by its own RLS policies.
    console.warn('Could not verify whether this account is an admin; keeping the authenticated session.', error);
    return false;
  }
  if (data?.is_admin !== true) return false;

  await supabase.auth.signOut();
  return true;
}

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [session, setSession] = useState<Session | null>(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let alive = true;

    const { data: listener } = supabase.auth.onAuthStateChange((_event, nextSession) => {
      if (alive) setSession(nextSession);
    });

    supabase.auth.getSession().then(async ({ data, error }) => {
      if (!alive) return;
      if (error) console.error('Unable to restore the Supabase session:', error);

      const candidate = data.session;
      if (candidate) {
        setSession(candidate);
        const isAdmin = await rejectAdminAccount();
        if (!alive) return;
        if (isAdmin) setSession(null);
      } else {
        setSession(null);
      }
      if (alive) setLoading(false);
    });

    return () => {
      alive = false;
      listener.subscription.unsubscribe();
    };
  }, []);

  const login = async (email: string, pass: string) => {
    const { data, error } = await supabase.auth.signInWithPassword({ email, password: pass });
    if (error) throw error;
    if (!data.session) throw new Error('Sign-in succeeded but no session was returned. Please try again.');
    if (await rejectAdminAccount()) {
      setSession(null);
      throw new Error('This is a backend administrator account. Please use the Admin Portal to sign in.');
    }
    // Commit the returned session to React state instead of relying only on the
    // asynchronous onAuthStateChange callback to update the storefront.
    setSession(data.session);
  };

  const register = async (name: string, email: string, pass: string, phone: string, address?: string) => {
    const { error } = await supabase.auth.signUp({
      email,
      password: pass,
      options: { data: { full_name: name, phone, address } },
    });
    if (error) throw error;
  };

  const logout = async () => {
    const { error } = await supabase.auth.signOut();
    if (error) throw error;
  };

  const user = mapUser(session?.user || null);

  return (
    <AuthContext.Provider value={{ user, session, login, register, logout, isAuthenticated: !!session, loading }}>
      {children}
    </AuthContext.Provider>
  );
};

export const useAuth = () => {
  const context = useContext(AuthContext);
  if (!context) throw new Error('useAuth must be used within an AuthProvider');
  return context;
};
