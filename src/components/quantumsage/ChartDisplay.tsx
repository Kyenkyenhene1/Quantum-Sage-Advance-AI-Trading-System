'use client';

import { Card, CardContent, CardHeader } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { BarChart3, ChevronDown } from 'lucide-react';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu';

interface ChartDisplayProps {
  currentPair: string;
  currentTimeframe: string;
  botMonitoredPairs: string[];
  onSelectChartPair: (pair: string) => void;
}

export function ChartDisplay({ currentPair, currentTimeframe, botMonitoredPairs, onSelectChartPair }: ChartDisplayProps) {
  const displayLabel = `${currentPair} - ${currentTimeframe}`;

  return (
    <Card>
      <CardHeader>
        {botMonitoredPairs.length > 1 ? (
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button
                variant="ghost"
                className="text-lg font-semibold px-1 py-0 h-auto justify-start"
                aria-label={`Currently selected ${currentPair} on ${currentTimeframe}. Select another pair.`}
              >
                {displayLabel}
                <ChevronDown className="h-4 w-4 ml-1 opacity-70" />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="start">
              {botMonitoredPairs.map(pair => (
                <DropdownMenuItem
                  key={pair}
                  onClick={() => onSelectChartPair(pair)}
                  disabled={pair === currentPair}
                >
                  {pair}
                </DropdownMenuItem>
              ))}
            </DropdownMenuContent>
          </DropdownMenu>
        ) : (
          <h2 className="text-lg font-semibold">{displayLabel}</h2>
        )}
      </CardHeader>
      <CardContent>
        <div className="h-[400px] bg-muted/30 dark:bg-muted/50 rounded-md flex flex-col items-center justify-center p-4 text-center">
          <BarChart3 size={40} className="mb-2 text-muted-foreground" />
          <p className="font-semibold">Market data unavailable</p>
          <p className="text-sm text-muted-foreground">
            Connect an authenticated broker price and candle feed to display a live chart.
          </p>
        </div>
      </CardContent>
    </Card>
  );
}
