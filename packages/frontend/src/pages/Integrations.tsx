import { NoWorkspaceState } from '@/components/NoWorkspaceState';
import { DashboardLayout } from '@/components/DashboardLayout';
import { FacebookConnectionForm } from '@/components/integrations/FacebookConnectionForm';
import { CheckoutIntegrationsSection } from '@/components/integrations/CheckoutIntegrationsSection';
import { MetaCapiCard } from '@/components/integrations/MetaCapiCard';
import { Separator } from '@/components/ui/separator';
import { useWorkspaceContext } from '@/contexts/WorkspaceContext';

export default function Integrations() {
  const { activeWorkspaceId, workspaces } = useWorkspaceContext();
  const hasWorkspace = workspaces.length > 0 && !!activeWorkspaceId;

  return (
    <DashboardLayout>
      <div className="space-y-8 animate-painel-in">
        {/* Header */}
        <div>
          <h1 className="text-xl font-semibold text-foreground">Integrações</h1>
          <p className="text-sm text-muted-foreground/70 mt-1">
            Conecte suas contas e configure webhooks
            {hasWorkspace && activeWorkspaceId && (
              <span className="ml-1">
                — Área: <span className="text-accent-readable font-medium">{workspaces.find(w => w.id === activeWorkspaceId)?.name}</span>
              </span>
            )}
          </p>
        </div>

        {!hasWorkspace ? (
          <NoWorkspaceState />
        ) : (
          <>
            {/* Facebook Ads - Developer App Form */}
            <FacebookConnectionForm />

            <Separator />

            {/* Checkout e rastreio: checkout, domínio, código, webhook e padrão de UTM */}
            <CheckoutIntegrationsSection />

            <Separator />

            <MetaCapiCard />

          </>
        )}
      </div>
    </DashboardLayout>
  );
}
