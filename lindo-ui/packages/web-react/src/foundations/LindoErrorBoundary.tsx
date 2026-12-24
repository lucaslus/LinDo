import React from "react";
import { LindoStatusBanner } from "../overlays/LindoStatusFeedback";

export interface LindoErrorBoundaryProps {
  /** Optional custom fallback renderer receiving the caught error and reset handler. */
  fallback?: (error: Error, reset: () => void) => React.ReactNode;
  title?: string;
  retryLabel?: string;
  onError?: (error: Error, info: React.ErrorInfo) => void;
  children: React.ReactNode;
}

interface LindoErrorBoundaryState {
  error: Error | null;
}

/**
 * Restrained React ErrorBoundary styled with LindoStatusBanner(kind="error")
 * so component crashes degrade gracefully without breaking surrounding panes.
 */
export class LindoErrorBoundary extends React.Component<
  LindoErrorBoundaryProps,
  LindoErrorBoundaryState
> {
  override state: LindoErrorBoundaryState = { error: null };

  static getDerivedStateFromError(error: Error): LindoErrorBoundaryState {
    return { error };
  }

  override componentDidCatch(error: Error, info: React.ErrorInfo): void {
    this.props.onError?.(error, info);
  }

  private handleReset = (): void => {
    this.setState({ error: null });
  };

  override render(): React.ReactNode {
    const { error } = this.state;
    if (!error) return this.props.children;
    if (this.props.fallback) {
      return this.props.fallback(error, this.handleReset);
    }
    return (
      <div className="p-3" role="alert">
        <LindoStatusBanner
          kind="error"
          title={this.props.title ?? "界面加载遇到异常"}
          description={error.message || "请重试以恢复当前区域。"}
          actionLabel={this.props.retryLabel ?? "重试"}
          onAction={this.handleReset}
        />
      </div>
    );
  }
}
