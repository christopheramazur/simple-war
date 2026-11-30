class_name LockstepTransport
extends RefCounted
## Routes encoded LockstepPackets between peers and a LockstepDriver
## (sw-5x6.7). `send` is the only thing a real backend (Steam P2P) overrides;
## `receive` is fed by it with the authenticated sender id.

var driver: LockstepDriver
## Peer id -> Callable(bytes: PackedByteArray); how to reach each remote peer.
var links: Dictionary = {}
var _net: NetTransport
var _on_packet: Callable
var _on_disconnect: Callable


func _init(lock_driver: LockstepDriver) -> void:
	driver = lock_driver


func send(peer: int, bytes: PackedByteArray) -> void:
	if links.has(peer):
		links[peer].call(bytes)


func broadcast(bytes: PackedByteArray) -> void:
	for p: int in driver.lockstep.slots:
		if p != driver.lockstep.local_peer and driver.lockstep.alive.has(p):
			send(p, bytes)


## Non-host peers: send the local orders to the host (host submits directly).
func send_local_orders(now_msec: int) -> void:
	var ls := driver.lockstep
	if ls.is_host():
		var sealed_packet := driver.submit_local(now_msec)
		if not sealed_packet.is_empty():
			broadcast(LockstepPacket.sealed(sealed_packet))
			driver.apply_orders(ls.sealed)
	else:
		send(ls.host, LockstepPacket.orders(ls.turn, ls.epoch, driver.local_orders()))


## Host: seal at the deadline if due and broadcast.
func tick(now_msec: int) -> void:
	var p := driver.seal_if_due(now_msec)
	if not p.is_empty():
		broadcast(LockstepPacket.sealed(p))
		driver.apply_orders(driver.lockstep.sealed)


## Handles one packet from `from_peer`. Returns false if it was dropped.
func receive(from_peer: int, bytes: PackedByteArray, now_msec: int) -> bool:
	var ls := driver.lockstep
	if not ls.alive.has(from_peer):
		return false
	var msg := LockstepPacket.decode(bytes)
	if msg.is_empty():
		ls._flag(from_peer, "malformed_packet")
		return false
	var b: Dictionary = msg["body"]
	match int(msg["type"]):
		LockstepPacket.Type.ORDERS:
			if not ls.is_host():
				return false
			var out := driver.receive_orders(from_peer, b["turn"], b["epoch"], b["orders"], now_msec)
			if not out.is_empty():
				broadcast(LockstepPacket.sealed(out))
				driver.apply_orders(ls.sealed)
			return true
		LockstepPacket.Type.SEALED:
			return driver.apply_sealed(b, from_peer)
		LockstepPacket.Type.HOST_CLAIM:
			return ls.claim_host(from_peer, b["epoch"])
		LockstepPacket.Type.HASH:
			ls.report_hash(from_peer, b["turn"], b["hash"])
			return true
	return false


## Binds a NetTransport (loopback, Steam) as the backend: every other slot
## becomes a link over `net`, and packets it receives feed `receive`. `clock`
## is a Callable returning the current msec (defaults to engine ticks).
## Call `net.poll()` each frame to deliver.
func attach(net: NetTransport, clock: Callable = Callable()) -> void:
	detach()
	for p: int in driver.lockstep.slots:
		if p != driver.lockstep.local_peer:
			links[p] = func(bytes: PackedByteArray) -> void: net.send(p, bytes)
	_on_packet = func(from_peer: int, data: PackedByteArray) -> void:
		var now: int = clock.call() if clock.is_valid() else Time.get_ticks_msec()
		receive(from_peer, data, now)
	_on_disconnect = func(peer: int) -> void: _drop(peer)
	_net = net
	net.packet_received.connect(_on_packet)
	net.peer_disconnected.connect(_on_disconnect)


## A transport-level disconnect: stop linking to the peer and let the session
## drop it (a dropped host hands over by epoch, see LockstepSession.drop_peer).
func _drop(peer: int) -> void:
	links.erase(peer)
	if driver.lockstep.alive.has(peer):
		driver.lockstep.drop_peer(peer)


## Unbinds from the NetTransport and drops the links (breaks the reference cycle).
func detach() -> void:
	if _net != null:
		if _net.packet_received.is_connected(_on_packet):
			_net.packet_received.disconnect(_on_packet)
		if _net.peer_disconnected.is_connected(_on_disconnect):
			_net.peer_disconnected.disconnect(_on_disconnect)
	_net = null
	_on_packet = Callable()
	_on_disconnect = Callable()
	links.clear()
