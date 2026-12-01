'use client';

import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { BarChart2 } from 'lucide-react';

export function TechnicalIndicatorsCard() {
  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center text-lg">
          <BarChart2 className="mr-2 text-primary" />
          Technical Indicators
        </CardTitle>
      </CardHeader>
      <CardContent>
        <p className="text-sm text-muted-foreground">
          Indicator values require live broker candles, which are not connected.
        </p>
      </CardContent>
    </Card>
  );
}
