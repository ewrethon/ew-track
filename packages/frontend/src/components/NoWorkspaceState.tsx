import { useState } from 'react';
import { Layers, Plus, AlertTriangle } from 'lucide-react';
import { Card, CardContent } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { useWorkspaces } from '@/hooks/useWorkspaces';
import { useWorkspaceContext } from '@/contexts/WorkspaceContext';

/**
 * Tela de "sem área". Cada usuário tem uma área só, criada no cadastro ou
 * pelo GET /workspaces. Se mesmo assim ela não existe, este botão cria — e,
 * se a API estiver falhando, mostra o erro em vez de uma mensagem genérica.
 */
export function NoWorkspaceState() {
  const { createWorkspace, error, isLoading } = useWorkspaces();
  const { setActiveWorkspace } = useWorkspaceContext();
  const [creating, setCreating] = useState(false);

  const handleCreate = async () => {
    setCreating(true);
    const ws = await createWorkspace('Principal');
    if (ws) setActiveWorkspace(ws.id);
    setCreating(false);
  };

  return (
    <Card className="border-dashed border-foreground/10">
      <CardContent className="flex flex-col items-center justify-center py-16 text-center">
        <div className="mb-4 flex h-14 w-14 items-center justify-center rounded-full bg-primary/10">
          <Layers className="h-7 w-7 text-accent-readable" />
        </div>
        <h2 className="text-lg font-semibold text-foreground mb-1">Crie sua área</h2>
        <p className="text-sm text-muted-foreground/70 max-w-sm mb-5">
          A área guarda as integrações, as vendas e as campanhas deste painel.
        </p>

        {error && (
          <div className="mb-5 flex max-w-md items-start gap-2 rounded-md border border-destructive/30 bg-destructive/5 px-3 py-2 text-left text-xs text-destructive">
            <AlertTriangle className="h-4 w-4 shrink-0" />
            <span>
              Não foi possível carregar suas áreas: {error.message}. Abra <code>/health</code> no
              navegador: se aparecer <code>degraded</code>, confira as variáveis do Supabase na Vercel
              e se o SQL do banco foi aplicado.
            </span>
          </div>
        )}

        <Button onClick={handleCreate} disabled={creating || isLoading} className="gap-1.5">
          <Plus className="h-4 w-4" />
          {creating ? 'Criando...' : 'Criar área'}
        </Button>
      </CardContent>
    </Card>
  );
}
