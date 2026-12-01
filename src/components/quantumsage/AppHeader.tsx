
'use client';

import { useEffect, useState } from 'react';
import { Bot, LogIn, Play, User as UserIcon, LogOut } from 'lucide-react';
import { Button } from '@/components/ui/button';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu';
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar';
import { cn } from '@/lib/utils';
import Link from 'next/link';

type Mt5Status = 'checking' | 'connected' | 'disconnected' | 'unavailable'

function Mt5ConnectionStatus() {
  const [status, setStatus] = useState<Mt5Status>('checking')

  useEffect(() => {
    let active = true
    const checkStatus = async () => {
      try {
        const response = await fetch('/api/mt5-status', { cache: 'no-store' })
        if (!response.ok) {
          throw new Error(`MT5 status request failed: ${response.status}`)
        }
        const result: { connected: boolean } = await response.json()
        if (active) setStatus(result.connected ? 'connected' : 'disconnected')
      } catch {
        if (active) setStatus('unavailable')
      }
    }

    void checkStatus()
    const intervalId = window.setInterval(() => void checkStatus(), 15_000)
    return () => {
      active = false
      window.clearInterval(intervalId)
    }
  }, [])

  const connected = status === 'connected'
  const label = status === 'checking'
    ? 'Checking MT5…'
    : status === 'connected'
      ? 'MT5 connected'
      : status === 'disconnected'
        ? 'MT5 not connected'
        : 'MT5 status unavailable'

  return (
    <span
      className="inline-flex items-center gap-2 rounded-full border px-3 py-2 text-xs font-semibold"
      role="status"
      aria-live="polite"
    >
      <span
        className={cn(
          'h-2 w-2 rounded-full',
          connected ? 'bg-green-500' : status === 'checking' ? 'bg-yellow-500' : 'bg-muted-foreground',
        )}
        aria-hidden="true"
      />
      {label}
    </span>
  )
}

export interface AppHeaderProps {
  user: { displayName: string, photoURL: string } | null;
  onLogout: () => void;
}

export function AppHeader({ user, onLogout }: AppHeaderProps) {
  const tradingButtonState = {
    text: "Execution unavailable",
    Icon: Play,
    className: "bg-muted text-muted-foreground",
    ariaLabel: "Trading is unavailable until a broker execution integration is configured.",
  };

  return (
    <header className="bg-card text-card-foreground shadow-md sticky top-0 z-40 border-b">
      <div className="container mx-auto px-4 py-3">
        <div className="flex flex-col sm:flex-row justify-between items-center gap-4">
          <Link href="/" className="flex items-center space-x-3" aria-label="QuantumSage Home">
            <Bot size={32} className="text-primary" />
            <div>
              <h1 className="text-xl font-bold text-primary">QuantumSage</h1>
              <p className="text-xs text-muted-foreground">Advanced AI Trading System</p>
            </div>
          </Link>

          <div className="flex flex-wrap items-center justify-center sm:justify-end gap-2 sm:gap-3">
            {user && <Mt5ConnectionStatus />}

            <Button
              size="sm"
              className={cn("rounded-full text-xs font-semibold shadow-sm", tradingButtonState.className)}
              aria-label={tradingButtonState.ariaLabel}
              disabled
            >
              <tradingButtonState.Icon />
              {tradingButtonState.text}
            </Button>
            
            {user ? (
               <DropdownMenu>
                <DropdownMenuTrigger asChild>
                  <Button variant="ghost" className="relative h-9 w-9 rounded-full">
                    <Avatar className="h-9 w-9">
                      <AvatarImage src={user.photoURL} alt={user.displayName} />
                      <AvatarFallback>{user.displayName.charAt(0)}</AvatarFallback>
                    </Avatar>
                  </Button>
                </DropdownMenuTrigger>
                <DropdownMenuContent className="w-56" align="end" forceMount>
                  <DropdownMenuLabel className="font-normal">
                    <div className="flex flex-col space-y-1">
                      <p className="text-sm font-medium leading-none">{user.displayName}</p>
                      <p className="text-xs leading-none text-muted-foreground">
                        Logged In
                      </p>
                    </div>
                  </DropdownMenuLabel>
                  <DropdownMenuSeparator />
                  <DropdownMenuItem disabled>
                    <UserIcon className="mr-2" />
                    Profile
                  </DropdownMenuItem>
                  <DropdownMenuItem onClick={onLogout}>
                    <LogOut className="mr-2" />
                    Log out
                  </DropdownMenuItem>
                </DropdownMenuContent>
              </DropdownMenu>
            ) : (
              <Link href="/login" passHref>
                <Button size="sm" variant="outline" className="rounded-full text-xs font-semibold">
                  <LogIn />
                  Login / Sign Up
                </Button>
              </Link>
            )}
          </div>
        </div>
      </div>
    </header>
  );
}
