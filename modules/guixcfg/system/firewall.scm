;;; Host input firewall（laptop）：default-deny + tailnet allow-all + LAN 发现类。
;;;
;;; 所有权：这是 system-owned host network policy。机制使用 pinned Guix 的
;;; 官方 nftables-service-type；规则内容静态声明在与本模块同目录的
;;; firewall.nft（source-relative local-file），由 shepherd 在 boot /
;;; reconfigure 时以 `nft -f` 加载。没有运行时 mutation、没有第二套
;;; firewall daemon。
;;;
;;; 策略（docs/architecture/network.md §8）：
;;;   - input 默认 drop（inet：IPv4 + IPv6 同一张表）；
;;;   - loopback 全放行（DSH/CUPS/mihomo controller/SmartDNS 等本地服务）；
;;;   - tailnet（tailscale0）全放行——tailnet 是用户自己的网络，身份由
;;;     WireGuard key 保证；
;;;   - 物理 LAN 只放行“局域网基础设施/发现”流量（DHCP、mDNS、SSDP、
;;;     ICMP echo、IPv6 ND/RA/MLD）；不放行 SSH、Sunshine、Web UI；
;;;   - 公网入站默认拒绝；例外只有 ICMP/ICMPv6 错误类（PMTUD/ND 必需）
;;;     与 UDP 41641（Tailscale WireGuard 直连端点）；
;;;   - output 全放行；forward 默认 drop（本机不做路由器；mihomo/Tailscale
;;;     都是用户态转发）。
;;;
;;; 边界：只做 input 过滤。mihomo 的 TUN/auto-redirect 与 Tailscale 的
;;; 用户态转发在 prerouting/output 各自拥有；规则文件不写 `flush ruleset`
;;; （否则会清掉 mihomo 自有 nft 表）。注意 Guix nftables service 的 stop
;;; 动作是 `nft flush ruleset`，运行中不要 stop/restart 该服务。

(define-module (guixcfg system firewall)
  #:use-module (gnu services) ;service
  #:use-module (gnu services networking) ;nftables-service-type、nftables-configuration
  #:use-module (guix gexp) ;local-file
  #:export (firewall-service))

(define (firewall-service)
  "Host input firewall：default-deny + tailnet allow-all + LAN discovery。
规则内容来自 source-relative 的 firewall.nft。"
  (service nftables-service-type
           (nftables-configuration
            (ruleset (local-file "firewall.nft")))))
