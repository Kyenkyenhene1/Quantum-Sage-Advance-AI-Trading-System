
'use client';

import { useState, useEffect } from 'react';
import { useRouter } from 'next/navigation';
import { getSession, signOut } from 'next-auth/react';
import { AppHeader } from '@/components/quantumsage/AppHeader';
import { StrategyControlCard } from '@/components/quantumsage/StrategyControlCard';
import { RiskManagementCard } from '@/components/quantumsage/RiskManagementCard';
import { MlModelStatusCard } from '@/components/quantumsage/MlModelStatusCard';
import { AccountDetailsCard } from '@/components/quantumsage/AccountDetailsCard';
import LazyChartDisplay from '@/components/quantumsage/LazyChartDisplay';
import LazyTechnicalIndicatorsCard from '@/components/quantumsage/LazyTechnicalIndicatorsCard';
import LazyTradingSignalsCard from '@/components/quantumsage/LazyTradingSignalsCard';
import LazyActiveTradesCard from '@/components/quantumsage/LazyActiveTradesCard';
import LazyNewsEventsCard from '@/components/quantumsage/LazyNewsEventsCard';
import LazySystemLogsCard from '@/components/quantumsage/LazySystemLogsCard';

// --- Types ---
interface User {
  displayName: string;
  photoURL: string;
}

interface LogEntry {
  type: 'info' | 'success' | 'error' | 'warning';
  message: string;
  timestamp: string;
}


export default function QuantumSagePage() {
  const router = useRouter();
  const [user, setUser] = useState<User | null>(null);
  const [loadingAuthState, setLoadingAuthState] = useState(true);

  // --- Dashboard State ---
  const [activeChartPair, setActiveChartPair] = useState('EURUSD');
  const [botSelectedPairs, setBotSelectedPairs] = useState<string[]>(['EURUSD']);
  const [activeTimeframe, setActiveTimeframe] = useState('D1');

  // --- Global Trading State ---
  const isLiveTradingActive = false;
  const isDemoTradingActive = false;
  
  const [systemLogs, setSystemLogs] = useState<LogEntry[]>([]);

  useEffect(() => {
    let active = true;

    const checkAuth = async () => {
      const isLocalPreview = process.env.NODE_ENV === 'development'
        && sessionStorage.getItem('quantumsage_preview') === 'true';
      const storedUser = isLocalPreview
        ? sessionStorage.getItem('quantumsage_user')
        : null;

      if (storedUser) {
        try {
          const previewUser = JSON.parse(storedUser) as User;
          if (active) {
            setUser(previewUser);
            setLoadingAuthState(false);
          }
          return;
        } catch (error) {
          console.error('Invalid local preview identity; checking authenticated session instead.', error);
          sessionStorage.removeItem('quantumsage_user');
          sessionStorage.removeItem('quantumsage_preview');
        }
      }

      try {
        const session = await getSession();
        if (!active) return;

        if (session?.user) {
          setUser({
            displayName: session.user.name || session.user.email || 'User',
            photoURL: session.user.image || '',
          });
        } else {
          router.replace('/login');
        }
      } catch (error) {
        console.error('Unable to verify dashboard session.', error);
        if (active) router.replace('/login');
      } finally {
        if (active) setLoadingAuthState(false);
      }
    };

    void checkAuth();
    return () => {
      active = false;
    };
  }, [router]);

  const handleLogout = async () => {
    const isLocalPreview = process.env.NODE_ENV === 'development'
      && sessionStorage.getItem('quantumsage_preview') === 'true';
    sessionStorage.removeItem('quantumsage_user');
    sessionStorage.removeItem('quantumsage_preview');
    setUser(null);
    if (isLocalPreview) {
      router.replace('/login');
      return;
    }

    await signOut({ callbackUrl: '/login' });
  };

  const handleBotSelectedPairsChange = (newPairs: string[]) => {
    setBotSelectedPairs(newPairs);
    if (newPairs.length > 0 && !newPairs.includes(activeChartPair)) {
      setActiveChartPair(newPairs[0]);
    } else if (newPairs.length === 0) {
      setActiveChartPair('EURUSD'); // Default
    }
  };

  if (loadingAuthState || !user) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-background">
        <div className="flex flex-col items-center">
          <p className="text-primary text-lg">Loading QuantumSage Dashboard...</p>
        </div>
      </div>
    );
  }

  return (
    <div className="min-h-screen flex flex-col font-sans bg-background text-foreground dark">
      <AppHeader
        user={user}
        onLogout={handleLogout}
      />
      <main className="container mx-auto px-2 sm:px-4 py-8 flex-grow">
        <div className="grid grid-cols-1 lg:grid-cols-4 gap-6">
          {/* Left Column */}
          <div className="lg:col-span-1 space-y-6">
            <StrategyControlCard
              selectedPairs={botSelectedPairs}
              onSelectedPairsChange={handleBotSelectedPairsChange}
              selectedTimeframe={activeTimeframe}
              onTimeframeChange={setActiveTimeframe}
              isGloballyLiveTrading={isLiveTradingActive}
              isGloballyDemoTrading={isDemoTradingActive}
            />
            <RiskManagementCard />
            <MlModelStatusCard />
            <AccountDetailsCard />
          </div>

          {/* Middle Column */}
          <div className="lg:col-span-2 space-y-6">
            <LazyChartDisplay
              currentPair={activeChartPair}
              currentTimeframe={activeTimeframe}
              botMonitoredPairs={botSelectedPairs}
              onSelectChartPair={setActiveChartPair}
            />
            <LazyTechnicalIndicatorsCard />
            <LazyTradingSignalsCard />
          </div>

          {/* Right Column */}
          <div className="lg:col-span-1 space-y-6">
            <LazyActiveTradesCard 
              activeTrades={[]}
              pnlSummary={null}
            />
            <LazyNewsEventsCard />
            <LazySystemLogsCard logs={systemLogs} setLogs={setSystemLogs} />
          </div>
        </div>
      </main>
      <footer className="text-center py-4 text-sm text-muted-foreground border-t">
        QuantumSage &copy; {new Date().getFullYear()} - Advanced AI Trading System
      </footer>
    </div>
  );
}
