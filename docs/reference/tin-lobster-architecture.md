# Tin Lobster — how the pieces fit (non-technical)

**Visual (README embed):** ![architecture](./tin-lobster-architecture.svg)

**Standalone HTML page:** download or open [`tin-lobster-architecture.html`](./tin-lobster-architecture.html) **as a local file** in your browser.  
Opening it through git host/GitHub’s file browser only shows source code — that is expected.

## One-sentence stack

Your devices → private path (home LAN or **Tailscale**) → **Ubuntu VM** hardened by **Tin Lobster** → **you (admin)** + **bot user (`lobster`)** → **OpenClaw** helper (gateway closed by default) → chat apps only with your permission.

## Nesting dolls

| Layer | Plain English |
|-------|----------------|
| Hardware / host | The physical PC, mini-PC, or cloud box (or the machine running VirtualBox/Proxmox/etc.) |
| Ubuntu VM | A clean “small computer inside a computer” — recommended home for the helper |
| Tin Lobster | The secure shell: firewall, updates, bot user, safe OpenClaw install path |
| Admin user (you) | SSH + sudo — you manage the house |
| Bot user (`lobster`) | No sudo, no SSH — only runs the helper |
| OpenClaw | The AI agent: chat, tools, memory — gateway not exposed to the public internet by default |
| Tailscale (optional, club-recommended) | Private remote driveway when you’re not on the home network |

## Flow (Mermaid)

```mermaid
flowchart TB
  subgraph you [You]
    L[Laptop]
    P[Phone]
    C[Chat apps]
  end

  TS[Private path: home LAN or Tailscale]

  subgraph hw [Your computer / mini-PC / cloud box]
    subgraph vm [Ubuntu VM — Tin Lobster shell]
      A[Admin user — you\nSSH + sudo]
      subgraph bot [Bot user — lobster]
        OC[OpenClaw helper\ngateway on loopback]
      end
      A -->|sudo -iu lobster| bot
    end
  end

  L --> TS
  P --> TS
  TS --> vm
  OC -.->|with your permission| C
```

## Security idea (one line)

The **VM is the outer fence**. The **bot account is limited on purpose**. The **gateway stays private** unless you carefully choose otherwise.

