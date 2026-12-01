'use client';

import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { Bell } from 'lucide-react';

export function TradingSignalsCard() {
  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center text-lg">
          <Bell className="mr-2 text-primary" />
          Trading Signals
        </CardTitle>
      </CardHeader>
      <CardContent>
        <p className="text-sm text-muted-foreground">
          No live model signal provider is connected. Signals will appear here after the external model is integrated.
        </p>
      </CardContent>
    </Card>
  );
}
