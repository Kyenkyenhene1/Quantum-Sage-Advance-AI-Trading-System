'use client';

import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { Wallet } from 'lucide-react';

export function AccountDetailsCard() {
  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center text-lg">
          <Wallet className="mr-2 text-primary" />
          Account Details
        </CardTitle>
      </CardHeader>
      <CardContent>
        <p className="text-sm text-muted-foreground">
          Broker account data is unavailable because no authenticated broker feed is connected.
        </p>
      </CardContent>
    </Card>
  );
}
