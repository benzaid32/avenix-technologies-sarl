"use client";

import Image from "next/image";
import { useEffect, useRef } from "react";
import attentionCard from "@/assets/media/desk-mobile-transition/attention-card.webp";
import deskToday from "@/assets/media/desk-mobile-transition/desk-today.webp";
import phoneException from "@/assets/media/desk-mobile-transition/phone-exception.webp";
import phoneOperations from "@/assets/media/desk-mobile-transition/phone-operations.webp";
import phoneToday from "@/assets/media/desk-mobile-transition/phone-today.webp";
import phonesFinal from "@/assets/media/desk-mobile-transition/phones-final.webp";

type DeskMobileTransitionProps = {
	copy: {
		eyebrow: string;
		title: string;
		body: string;
		desktopAlt: string;
		phonesAlt: string;
		disclosure: string;
	};
};

const clamp = (value: number) => Math.min(1, Math.max(0, value));

function phase(progress: number, start: number, end: number) {
	const value = clamp((progress - start) / (end - start));
	return value * value * (3 - 2 * value);
}

function setProgressVariables(element: HTMLElement, progress: number) {
	const deskIn = phase(progress, 0, 0.16);
	const extract = phase(progress, 0.14, 0.38);
	const fold = phase(progress, 0.34, 0.56);
	const aperture = phase(progress, 0.43, 0.7);
	const phone = phase(progress, 0.45, 0.72);
	const orbit = phase(progress, 0.65, 0.85);
	const finale = phase(progress, 0.79, 0.98);
	const cardIn = phase(progress, 0.15, 0.23);
	const cardOut = phase(progress, 0.49, 0.58);
	const deskOut = phase(progress, 0.28, 0.5);

	const values: Record<string, number> = {
		"--scene-progress": progress,
		"--desk-in": deskIn,
		"--desk-out": deskOut,
		"--extract": extract,
		"--card-visible": cardIn * (1 - cardOut),
		"--fold": fold,
		"--aperture": aperture,
		"--phone": phone,
		"--phone-visible": phase(progress, 0.46, 0.54),
		"--orbit": orbit,
		"--finale": finale,
	};

	for (const [name, value] of Object.entries(values)) {
		element.style.setProperty(name, value.toFixed(4));
	}

	const channel = (dark: number, light: number) =>
		Math.round(dark + (light - dark) * aperture);
	element.style.setProperty(
		"--provenance-color",
		`rgb(${channel(237, 21)} ${channel(241, 52)} ${channel(238, 43)} / 78%)`,
	);
}

export function DeskMobileTransition({ copy }: DeskMobileTransitionProps) {
	const sceneRef = useRef<HTMLElement>(null);

	useEffect(() => {
		const scene = sceneRef.current;
		if (!scene) return;

		const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
		let reduced = reducedMotion.matches;
		let sceneTop = 0;
		let travel = 1;
		let target = 0;
		let current = 0;
		let frame = 0;
		let lastFrameTime = 0;

		const stopFrame = () => {
			if (frame) window.cancelAnimationFrame(frame);
			frame = 0;
			lastFrameTime = 0;
		};

		const render = (time: number) => {
			if (!lastFrameTime) lastFrameTime = time;
			const frameRatio = Math.min(4, (time - lastFrameTime) / (1000 / 60));
			const smoothing = 1 - 0.9 ** Math.max(0.25, frameRatio);
			current += (target - current) * smoothing;
			lastFrameTime = time;

			if (Math.abs(target - current) < 0.0004) current = target;
			setProgressVariables(scene, current);

			if (current === target) {
				frame = 0;
				lastFrameTime = 0;
				return;
			}

			frame = window.requestAnimationFrame(render);
		};

		const startFrame = () => {
			if (!frame) frame = window.requestAnimationFrame(render);
		};

		const updateTarget = (immediate = false) => {
			if (reduced) return;
			target = clamp((window.scrollY - sceneTop) / travel);
			if (immediate) {
				current = target;
				setProgressVariables(scene, current);
				return;
			}
			startFrame();
		};

		const measure = () => {
			const bounds = scene.getBoundingClientRect();
			sceneTop = window.scrollY + bounds.top;
			travel = Math.max(1, scene.offsetHeight - window.innerHeight);
			updateTarget(true);
		};

		const applyMotionPreference = () => {
			reduced = reducedMotion.matches;
			stopFrame();
			scene.dataset.motion = reduced ? "reduced" : "enhanced";

			if (reduced) {
				target = 1;
				current = 1;
				setProgressVariables(scene, 1);
				return;
			}

			window.requestAnimationFrame(measure);
		};

		const handleVisibility = () => {
			if (!document.hidden) updateTarget(true);
		};
		const handleScroll = () => updateTarget();

		applyMotionPreference();
		window.addEventListener("scroll", handleScroll, { passive: true });
		window.addEventListener("resize", measure, { passive: true });
		document.addEventListener("visibilitychange", handleVisibility);
		reducedMotion.addEventListener("change", applyMotionPreference);

		return () => {
			stopFrame();
			window.removeEventListener("scroll", handleScroll);
			window.removeEventListener("resize", measure);
			document.removeEventListener("visibilitychange", handleVisibility);
			reducedMotion.removeEventListener("change", applyMotionPreference);
		};
	}, []);

	return (
		<section
			className="desk-mobile-scene"
			ref={sceneRef}
			aria-labelledby="desk-mobile-title"
		>
			<div className="desk-mobile-stage">
				<div className="transition-warm-aperture" aria-hidden="true" />

				<figure className="transition-desk">
					<div className="transition-desk-glow" aria-hidden="true" />
					<Image
						src={deskToday}
						alt={copy.desktopAlt}
						sizes="(max-width: 760px) 150vw, 84vw"
					/>
					<div className="transition-desk-sheen" aria-hidden="true" />
				</figure>

				<Image
					className="transition-attention-card"
					src={attentionCard}
					alt=""
					aria-hidden="true"
					sizes="(max-width: 760px) 76vw, 29vw"
				/>

				<div className="transition-data-spine" aria-hidden="true">
					<span />
					<span />
					<span />
				</div>

				<div
					className="transition-phone-cluster"
					role="img"
					aria-label={copy.phonesAlt}
				>
					<Image
						className="transition-phone transition-phone-operations"
						src={phoneOperations}
						alt=""
						sizes="(max-width: 760px) 37vw, 20vw"
					/>
					<Image
						className="transition-phone transition-phone-today"
						src={phoneToday}
						alt=""
						sizes="(max-width: 760px) 48vw, 24vw"
					/>
					<Image
						className="transition-phone transition-phone-exception"
						src={phoneException}
						alt=""
						sizes="(max-width: 760px) 36vw, 19vw"
					/>
				</div>

				<figure className="transition-static-visual">
					<Image
						src={phonesFinal}
						alt={copy.phonesAlt}
						sizes="(max-width: 760px) 100vw, 62vw"
					/>
				</figure>

				<div className="transition-final-copy">
					<p className="kicker">{copy.eyebrow}</p>
					<h2 id="desk-mobile-title">{copy.title}</h2>
					<p>{copy.body}</p>
				</div>

				<p className="transition-provenance">{copy.disclosure}</p>
			</div>
		</section>
	);
}
