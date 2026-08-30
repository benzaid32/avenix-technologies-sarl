export const locales = ["fr", "en"] as const;

export type Locale = (typeof locales)[number];

export function isLocale(value: string): value is Locale {
	return locales.includes(value as Locale);
}

type LandingContent = {
	skip: string;
	nav: { product: string; workflow: string; access: string };
	hero: {
		eyebrow: string;
		title: string;
		copy: string;
		cta: string;
		imageAlt: string;
		disclosure: string;
	};
	audience: { line: string; items: string[] };
	intro: {
		eyebrow: string;
		title: string;
		copy: string;
		button: string;
		imageAlt: string;
	};
	workflow: {
		eyebrow: string;
		title: string;
		copy: string;
		steps: Array<{
			number: string;
			title: string;
			copy: string;
			imageAlt: string;
		}>;
		disclosure: string;
	};
	overview: {
		eyebrow: string;
		title: string;
		copy: string;
		tags: string[];
		imageAlt: string;
		disclosure: string;
	};
	hardware: {
		eyebrow: string;
		title: string;
		copy: string;
		points: string[];
		imageAlt: string;
		detailAlt: string;
		viewsAlt: string;
		disclosure: string;
	};
	checkin: {
		eyebrow: string;
		title: string;
		copy: string;
		imageAlt: string;
	};
	transition: {
		eyebrow: string;
		title: string;
		body: string;
		desktopAlt: string;
		phonesAlt: string;
		disclosure: string;
	};
	trust: {
		eyebrow: string;
		title: string;
		copy: string;
		points: string[];
		imageAlt: string;
		disclosure: string;
	};
	pilot: {
		eyebrow: string;
		title: string;
		copy: string;
		note: string;
		cta: string;
	};
	footer: { statement: string; routes: string };
};

const demoLabel = {
	fr: "Établissement de démonstration",
	en: "Demo property",
};

export const content: Record<Locale, LandingContent> = {
	fr: {
		skip: "Aller au contenu",
		nav: {
			product: "Produit",
			workflow: "Fonctionnement",
			access: "Accès client",
		},
		hero: {
			eyebrow: "Logiciel de réception · Maroc",
			title: "Pilotez la réception. Depuis une seule vue claire.",
			copy: "Chambres, séjours, occupants, arrivées, départs et exceptions du jour — dans une même vue de travail.",
			cta: "Voir le produit",
			imageAlt:
				"Interface Avenix avec données synthétiques sur ordinateur, tablette et téléphone",
			disclosure: demoLabel.fr,
		},
		audience: {
			line: "Pour les équipes d'hébergements indépendants.",
			items: [
				"Riads",
				"Hôtels indépendants",
				"Maisons d'hôtes",
				"Réceptions partagées",
			],
		},
		intro: {
			eyebrow: "À la réception",
			title: "Trouvez la chambre. Faites avancer le séjour.",
			copy: "Vérifiez l'état de la chambre, ouvrez le séjour et laissez un dossier exploitable au service suivant.",
			button: "Voir le flux",
			imageAlt:
				"Réception d'un riad marocain avec comptoir en bois, zellige et clé de chambre",
		},
		workflow: {
			eyebrow: "Un service de réception",
			title: "Planifier. Accueillir. Relire.",
			copy: "Le même dossier suit le séjour.",
			steps: [
				{
					number: "1",
					title: "Planifier le séjour",
					copy: "Voir les disponibilités et agir sans créer de chevauchement.",
					imageAlt:
						"Calendrier de réservations Avenix avec données synthétiques",
				},
				{
					number: "2",
					title: "Accueillir chaque occupant",
					copy: "Saisir le minimum nécessaire et confirmer avant d'enregistrer.",
					imageAlt: "Fiche occupant Avenix avec données synthétiques",
				},
				{
					number: "3",
					title: "Relire la journée",
					copy: "Résoudre les exceptions avant de produire un document autorisé.",
					imageAlt: "Revue d'export Avenix avec données synthétiques",
				},
			],
			disclosure: demoLabel.fr,
		},
		overview: {
			eyebrow: "Vue du jour",
			title: "Les chambres et le travail du jour, ensemble.",
			copy: "Chambres, arrivées, départs, occupants et exceptions dans la même vue de travail.",
			tags: [
				"Chambres",
				"Réservations",
				"Occupants",
				"Arrivées",
				"Départs",
				"Exceptions",
			],
			imageAlt:
				"Vue d'ensemble Avenix avec données opérationnelles synthétiques",
			disclosure: demoLabel.fr,
		},
		hardware: {
			eyebrow: "Au comptoir",
			title: "Saisie assistée. Confirmation par la réception.",
			copy: "Le scanner accompagne la saisie. La réception relit chaque champ avant enregistrement.",
			points: [
				"Saisie assistée",
				"Confirmation humaine",
				"Aucune image brute conservée par défaut",
			],
			imageAlt: "Scanner de documents Avenix sur fond transparent",
			detailAlt:
				"Détails du scanner Avenix, surface, zone de lecture et connectique",
			viewsAlt: "Scanner Avenix présenté sous cinq angles",
			disclosure: "Étude matérielle",
		},
		checkin: {
			eyebrow: "Dossier d'arrivée",
			title: "Lire. Relire. Confirmer.",
			copy: "Rien n'est enregistré avant confirmation par la réception.",
			imageAlt:
				"Flux Avenix en quatre étapes pour préparer et confirmer un dossier d'arrivée",
		},
		transition: {
			eyebrow: "Compagnon mobile · Prévu",
			title: "Le suivi continue hors du comptoir.",
			body: "Arrivées, départs, chambres prêtes et exceptions du jour, dans une vue ciblée pour les responsables.",
			desktopAlt: "Vue du jour Avenix avec données synthétiques sur ordinateur",
			phonesAlt:
				"Trois écrans mobiles Avenix prévus pour la vue du jour, les opérations et une exception de chambre",
			disclosure: demoLabel.fr,
		},
		trust: {
			eyebrow: "Accès et dossiers",
			title: "Le modèle d'accès commence par l'établissement.",
			copy: "Droits par rôle, cohérence par établissement et journal des actions sensibles.",
			points: [
				"Accès par rôle",
				"Journal des actions",
				"Aucune image d'identité brute",
				"Sauvegarde et restauration",
			],
			imageAlt: "Modèle d'accès et de séparation des données Avenix",
			disclosure: "Modèle système",
		},
		pilot: {
			eyebrow: "Ouarzazate",
			title: "Un établissement pour commencer.",
			copy: "On cartographie le service, on saisit les faits confirmés, puis on teste le flux de réception.",
			note: "Sur invitation.",
			cta: "Ouvrir l'accès client",
		},
		footer: {
			statement: "Un poste de réception plus clair, construit au Maroc.",
			routes: "Français / English",
		},
	},
	en: {
		skip: "Skip to content",
		nav: {
			product: "Product",
			workflow: "How it works",
			access: "Client access",
		},
		hero: {
			eyebrow: "Front desk software · Morocco",
			title: "Run the front desk. From one clear view.",
			copy: "Rooms, stays, occupants, arrivals, departures, and today's exceptions — in one working view.",
			cta: "See the product",
			imageAlt:
				"Avenix interface with synthetic data on a desktop, tablet, and phone",
			disclosure: demoLabel.en,
		},
		audience: {
			line: "For independent accommodation teams.",
			items: [
				"Riads",
				"Independent hotels",
				"Guesthouses",
				"Shared front desks",
			],
		},
		intro: {
			eyebrow: "At reception",
			title: "Find the room. Move the stay forward.",
			copy: "Check the room state, open the stay, and leave the next shift a usable record.",
			button: "See the workflow",
			imageAlt:
				"Moroccan riad reception with a timber desk, zellige tiles, and a room key",
		},
		workflow: {
			eyebrow: "A reception shift",
			title: "Plan. Check in. Review.",
			copy: "The same record follows the stay.",
			steps: [
				{
					number: "1",
					title: "Plan the stay",
					copy: "See availability and act without creating an overlap.",
					imageAlt: "Avenix reservation calendar with synthetic data",
				},
				{
					number: "2",
					title: "Welcome every occupant",
					copy: "Enter only what is needed and confirm before saving.",
					imageAlt: "Avenix occupant record with synthetic data",
				},
				{
					number: "3",
					title: "Review the day",
					copy: "Resolve exceptions before producing a permitted document.",
					imageAlt: "Avenix export review with synthetic data",
				},
			],
			disclosure: demoLabel.en,
		},
		overview: {
			eyebrow: "Daily view",
			title: "Today's rooms and work, together.",
			copy: "Rooms, arrivals, departures, occupants, and exceptions in the same working view.",
			tags: [
				"Rooms",
				"Reservations",
				"Occupants",
				"Arrivals",
				"Departures",
				"Exceptions",
			],
			imageAlt: "Avenix overview with synthetic operational data",
			disclosure: demoLabel.en,
		},
		hardware: {
			eyebrow: "At the counter",
			title: "Assisted entry. Reception confirmation.",
			copy: "The scanner supports entry. Reception reviews every field before saving.",
			points: [
				"Assisted entry",
				"Human confirmation",
				"No raw image retained by default",
			],
			imageAlt: "Avenix document scanner on a transparent background",
			detailAlt: "Avenix scanner surface, scan area, and connection details",
			viewsAlt: "Avenix scanner shown from five angles",
			disclosure: "Hardware study",
		},
		checkin: {
			eyebrow: "Arrival record",
			title: "Read. Review. Confirm.",
			copy: "Nothing is saved until reception confirms the record.",
			imageAlt:
				"Four-stage Avenix flow for preparing and confirming an arrival record",
		},
		transition: {
			eyebrow: "Mobile companion · Planned",
			title: "The desk does not end at the desk.",
			body: "Today’s arrivals, departures, room readiness, and exceptions in a focused view for owners and managers.",
			desktopAlt: "Avenix Today view with synthetic data on a desktop",
			phonesAlt:
				"Three planned Avenix mobile screens for Today, Operations, and a room exception",
			disclosure: demoLabel.en,
		},
		trust: {
			eyebrow: "Access and records",
			title: "The access model starts with the property.",
			copy: "Role-based access, property-level consistency, and an audit record for sensitive actions.",
			points: [
				"Role-based access",
				"Action log",
				"No raw identity images",
				"Backup and restore",
			],
			imageAlt: "Avenix access and data-separation model",
			disclosure: "System model",
		},
		pilot: {
			eyebrow: "Ouarzazate",
			title: "Start with one property.",
			copy: "We map the shift, enter confirmed facts, then test the front-desk workflow.",
			note: "By invitation.",
			cta: "Open client access",
		},
		footer: {
			statement: "A clearer front desk, built in Morocco.",
			routes: "Français / English",
		},
	},
};

export function getClientAccessUrl(): string | null {
	const configured = process.env.AVENIX_PMS_SITE_URL?.trim();
	const candidate =
		configured ||
		(process.env.NODE_ENV === "development"
			? "http://localhost:3000/login"
			: "");

	if (!candidate) return null;

	try {
		const url = new URL(candidate);
		const allowed =
			url.protocol === "https:" ||
			(process.env.NODE_ENV === "development" && url.protocol === "http:");
		return allowed ? url.toString() : null;
	} catch {
		return null;
	}
}
