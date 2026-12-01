'use client';

import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { Newspaper } from 'lucide-react';

export function NewsEventsCard() {
  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center text-lg">
          <Newspaper className="mr-2 text-primary" />
          News &amp; Events
        </CardTitle>
      </CardHeader>
      <CardContent>
        <p className="text-sm text-muted-foreground">
          No live economic news feed is connected. Event timing and impact are unavailable.
        </p>
      </CardContent>
    </Card>
  );
}
