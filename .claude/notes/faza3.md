CLAUDE CODE DO NOT READ OR USE THIS. 
HERE ARE MY NOTES 


Krótko: małe rozmowy — umiarkowanie trudne i wpinają się w to, co masz; skala Discorda — to osobny produkt, nie slice. Powód jest architektoniczny: głos to WebRTC, zupełnie inna bestia niż czat tekstowy.
Co istotne — Rails robi tu mało, i to mało już masz. Media (strumienie audio) nigdy nie przechodzą przez Twój serwer. Rails odpowiada wyłącznie za signaling (wymianę SDP offer/answer i kandydatów ICE) i autoryzację. Signaling to po prostu kolejny kanał Action Cable, a autoryzację bierzesz z RoomPolicy. Czyli warstwa Railsowa jest mała i pasuje do stacku.
Cała trudność siedzi w topologii mediów i infrastrukturze:

Mesh (P2P) — każdy łączy się z każdym bezpośrednio. Proste, bez serwera mediów. Ale skaluje się fatalnie: N osób = N×(N-1) połączeń, każdy klient wysyła N-1 strumieni. OK dla 2-4 osób, umiera przy ~5+. To jest ta „łatwa" wersja.
SFU (Selective Forwarding Unit) — każdy wysyła jeden strumień do serwera mediów, ten rozsyła resztę. Tak działa Discord/Zoom/huddle Slacka. Skaluje się, ale potrzebujesz serwera mediów (LiveKit to dziś najprzyjaźniejszy self-host, alternatywnie mediasoup/Janus/Jitsi). To osobny serwis do utrzymania.
Niezależnie od topologii potrzebujesz TURN (coturn) do przejścia przez NAT — klienci za symetrycznym NAT-em nie połączą się P2P i ruch musi się przekazać przez TURN. To realny koszt infra i pasma.

Uczciwa ocena:

1:1 lub mały huddle (≤4) przez mesh + coturn: realny moduł na kilka tygodni, głównie JS po stronie klienta + deploy coturna, signaling po Twoim Action Cable. Sensowny, wyróżniający dodatek do portfolio.
Skala Discorda (duże pokoje, screen share, odporność): wymaga SFU, opsu, budżetu pasma, echo cancellation, jitter, logiki reconnect, kwiatków mobilnych. To produkt sam w sobie.

Gdzie to wsadzić: jest niezależne od MessageComponent, więc technicznie mógłby to być osobny worktree, ale zależność od coturn/SFU czyni z tego raczej samodzielny spike Fazy 2/3, nie wpleciony w track wiadomości. Jeśli wchodzisz — scopuj jako „głos dla małych huddli, signaling po Action Cable, coturn na NAT, SFU dopiero powyżej ~4", i nie obiecuj skali Discorda.
