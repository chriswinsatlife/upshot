import { useCallback, useEffect, useRef, useState } from "react";

export type RecordingSource = "voice" | "camera" | "screen";

export interface FinishedRecording {
  file: Blob;
  url: string;
  kind: "audio" | "video";
  seconds: number;
}

type RecorderState =
  | { status: "idle" }
  | { status: "starting"; source: RecordingSource }
  | {
      status: "recording";
      source: RecordingSource;
      seconds: number;
      stream: MediaStream;
    }
  | { status: "finished"; recording: FinishedRecording }
  | { status: "failed"; message: string };

const MAX_SECONDS = 300;
const TYPES = {
  audio: ["audio/webm;codecs=opus", "audio/mp4", "audio/webm"],
  video: ["video/webm;codecs=vp9,opus", "video/webm", "video/mp4"],
};

async function openStream(source: RecordingSource): Promise<MediaStream> {
  if (source === "voice") {
    return navigator.mediaDevices.getUserMedia({ audio: true });
  }
  if (source === "camera") {
    return navigator.mediaDevices.getUserMedia({
      audio: true,
      video: { width: 1280, height: 720 },
    });
  }
  const screen = await navigator.mediaDevices.getDisplayMedia({ video: true });
  const voice = await navigator.mediaDevices
    .getUserMedia({ audio: true })
    .catch(() => null);
  for (const track of voice?.getAudioTracks() ?? []) screen.addTrack(track);
  return screen;
}

export function useRecorder() {
  const [state, setState] = useState<RecorderState>({ status: "idle" });
  const recorder = useRef<MediaRecorder | null>(null);
  const discard = useRef(false);

  const stop = useCallback(() => {
    if (recorder.current?.state === "recording") recorder.current.stop();
  }, []);

  const reset = useCallback(() => {
    discard.current = true;
    stop();
    setState((current) => {
      if (current.status === "finished") {
        URL.revokeObjectURL(current.recording.url);
      }
      return { status: "idle" };
    });
  }, [stop]);

  useEffect(
    () => () => {
      discard.current = true;
      if (recorder.current?.state === "recording") recorder.current.stop();
    },
    [],
  );

  const start = useCallback(async (source: RecordingSource) => {
    setState({ status: "starting", source });
    discard.current = false;
    let stream: MediaStream;
    try {
      stream = await openStream(source);
    } catch {
      setState({
        status: "failed",
        message:
          source === "screen"
            ? "Screen recording was not allowed"
            : "The microphone or camera was not allowed",
      });
      return;
    }

    const kind = source === "voice" ? "audio" : "video";
    const mimeType = TYPES[kind].find((type) =>
      MediaRecorder.isTypeSupported(type),
    );
    const active = new MediaRecorder(stream, { mimeType });
    recorder.current = active;
    const chunks: Array<Blob> = [];
    const startedAt = performance.now();
    const elapsed = () => (performance.now() - startedAt) / 1000;
    const timer = window.setInterval(() => {
      if (elapsed() >= MAX_SECONDS) active.stop();
      else {
        setState({
          status: "recording",
          source,
          seconds: Math.floor(elapsed()),
          stream,
        });
      }
    }, 250);

    active.ondataavailable = (event) => {
      if (event.data.size > 0) chunks.push(event.data);
    };
    active.onstop = () => {
      window.clearInterval(timer);
      for (const track of stream.getTracks()) track.stop();
      if (discard.current) return;
      const file = new Blob(chunks, { type: active.mimeType });
      setState({
        status: "finished",
        recording: {
          file,
          url: URL.createObjectURL(file),
          kind,
          seconds: elapsed(),
        },
      });
    };
    stream.getVideoTracks()[0]?.addEventListener("ended", () => {
      if (active.state === "recording") active.stop();
    });
    active.start(1000);
    setState({ status: "recording", source, seconds: 0, stream });
  }, []);

  return { state, start, stop, reset };
}
