'use client';

import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { Brain } from 'lucide-react';

export function MlModelStatusCard() {
  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center text-lg">
          <Brain className="mr-2 text-primary" />
          ML Model Status
        </CardTitle>
      </CardHeader>
      <CardContent className="space-y-2">
        <p className="text-sm font-medium">External model not connected</p>
        <p className="text-sm text-muted-foreground">
          This app currently provides AI analysis flows and signal journaling; it does not train or run a Buy/Sell model.
          Training status and accuracy cannot be reported until a real model service is integrated.
        </p>
      </CardContent>
    </Card>
  );
}
