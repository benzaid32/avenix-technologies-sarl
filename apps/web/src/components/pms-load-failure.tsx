import { AlertTriangle } from "lucide-react";

export function PmsLoadFailure() {
  return (
    <section className="pms-load-failure" role="alert">
      <AlertTriangle aria-hidden="true" size={22} />
      <div>
        <h2>Données opérationnelles indisponibles</h2>
        <p>
          Aucune valeur de remplacement n’est affichée. Actualisez la page; si le problème persiste,
          conservez les opérations sur votre registre de continuité jusqu’au rétablissement.
        </p>
      </div>
    </section>
  );
}
