;;; Host input firewall 测试：静态规则契约 + system wiring。
;;;
;;; 只断言项目自有策略（default-deny、tailnet allow-all、LAN 发现类、
;;; 公网例外、loopback/forward/output 语义）与 host 接线；不对
;;; nftables-service-type 本身做行为测试（pinned Guix 官方机制）。

(use-modules (gnu services) ;service?、service-kind、service-value
             (gnu services networking) ;nftables-configuration?/ruleset
             (guix gexp) ;local-file?、local-file-name
             (guixcfg system firewall)
             (guixcfg hosts lenovo-legion-y7000p)
             (ice-9 textual-ports)
             (srfi srfi-1)
             (srfi srfi-64))

(test-runner-current (test-runner-simple))

(define %ruleset
  (call-with-input-file "modules/guixcfg/system/firewall.nft"
    get-string-all))

(define (contains? s)
  (string-contains %ruleset s))

(test-begin "firewall")

;; ── 1. 规则集策略契约 ───────────────────────────────────────
(test-assert "input chain is default-deny"
             (contains? "type filter hook input priority 0; policy drop;"))

(test-assert "forward chain is default-deny"
             (contains? "type filter hook forward priority 0; policy drop;"))

(test-assert "output chain accepts"
             (contains? "type filter hook output priority 0; policy accept;"))

(test-assert "loopback is accepted"
             (contains? "iifname \"lo\" accept"))

(test-assert "tailnet is allow-all"
             (contains? "iifname \"tailscale0\" accept"))

(test-assert "tailscale wireguard endpoint is accepted"
             (contains? "udp dport 41641 accept"))

(test-assert "dhcpv4 client replies are accepted from LAN"
             (contains? "udp sport 67 udp dport 68"))

(test-assert "lan discovery ports (mdns/ssdp) are accepted"
             (contains? "udp dport { 5353, 1900 }"))

(test-assert "icmpv6 essential types are accepted (pmtud/nd/mld)"
             (and (contains? "packet-too-big")
                  (contains? "nd-router-advert")
                  (contains? "mld-listener-query")))

(test-assert "icmp error types are accepted"
             (contains?
              "icmp type { destination-unreachable, time-exceeded, parameter-problem }"))

;; ── 2. 必须被拒绝的暴露面（LAN/公网不放服务端口）─────────────
(test-assert "lan/public ssh is not allowed"
             (not (contains? "dport 22")))

(test-assert "sunshine streaming ports are not allowed on physical interfaces"
 (and (not (contains? "47984"))
      (not (contains? "48010"))
      (not (contains? "47998"))
      (not (contains? "47990"))))

;; ── 3. 不拥有其他 nft 表 ────────────────────────────────────
(test-assert "ruleset does not flush other tables (mihomo ownership)"
             (not (contains? "flush ruleset")))

;; ── 4. service wiring ───────────────────────────────────────
(define %nft-service
  (find (lambda (svc)
          (and (service? svc)
               (eq? 'nftables
                    (service-type-name (service-kind svc)))))
        %lenovo-legion-y7000p-services))

(test-assert "laptop contributes exactly one nftables service"
             (and %nft-service
                  (= 1
                     (length (filter (lambda (svc)
                                       (and (service? svc)
                                            (eq? 'nftables
                                                 (service-type-name (service-kind
                                                                     svc)))))
                                     %lenovo-legion-y7000p-services)))))

(test-assert "nftables service points at the source-relative ruleset"
             (let ((conf (service-value %nft-service)))
               (and (nftables-configuration? conf)
                    (local-file? (nftables-configuration-ruleset conf))
                    (string=? "firewall.nft"
                              (local-file-name (nftables-configuration-ruleset
                                                conf))))))

(test-end "firewall")
