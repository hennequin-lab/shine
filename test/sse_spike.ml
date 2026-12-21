(* SSE transport spike — proves cohttp-eio can host a long-lived chunked
   response (server-sent events) whose body is a custom [Eio.Flow.source]
   that blocks on an [Eio.Condition] until the next frame is broadcast.
   This is the transport PLAN.md §10 (the live talk) builds on.

   Run:    dune exec ./test/sse_spike.exe
   Probe:  curl -sN http://127.0.0.1:8799/stream     (4 frames, 600 ms apart,
                                                       then end-of-stream) *)

let port = 8799

(* the broadcast cell: the latest frame and its revision; closed at EOS *)
let mutex = Eio.Mutex.create ()
let cond = Eio.Condition.create ()
let frame = ref ""
let rev = ref 0
let closed = ref false

let push s =
  Eio.Mutex.use_rw ~protect:true mutex (fun () -> frame := s; incr rev);
  Eio.Condition.broadcast cond

let close () =
  Eio.Mutex.use_rw ~protect:true mutex (fun () -> closed := true);
  Eio.Condition.broadcast cond

(* a subscriber source: one per connection, consuming frames by revision *)
module Src = struct
  type t = { mutable seen : int }

  let read_methods : t Eio.Flow.read_method list = []

  let single_read (t : t) buf =
    Eio.Mutex.use_rw ~protect:true mutex (fun () ->
        while (not !closed) && !rev = t.seen do
          Eio.Condition.await cond mutex
        done;
        if !closed && !rev = t.seen then raise End_of_file
        else begin
          let s = !frame in
          let len = min (String.length s) (Cstruct.length buf) in
          Cstruct.blit_from_string s 0 buf 0 len;
          t.seen <- !rev;
          len
        end)
end

let () =
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let clock = Eio.Stdenv.clock env in
  (* producer: 4 frames, 600 ms apart, then end-of-stream *)
  Eio.Fiber.fork ~sw (fun () ->
      for i = 1 to 4 do
        Eio.Time.sleep clock 0.6;
        push (Printf.sprintf "data: frame %d emitted %.3f\n\n" i (Unix.gettimeofday ()))
      done;
      Eio.Time.sleep clock 0.3;
      close ());
  let sse_response () =
    let body = Eio.Resource.T (Src.{ seen = 0 }, Eio.Flow.Pi.source (module Src)) in
    Cohttp_eio.Server.respond
      ~headers:
        (Http.Header.of_list
           [ ("content-type", "text/event-stream"); ("cache-control", "no-cache") ])
      ~status:`OK ~body ()
  in
  let callback _conn (req : Http.Request.t) _body =
    match Uri.path (Cohttp.Request.uri req) with
    | "/stream" -> sse_response ()
    | _ ->
      Cohttp_eio.Server.respond
        ~headers:(Http.Header.of_list [ ("content-type", "text/plain") ])
        ~status:`OK ~body:(Cohttp_eio.Body.of_string "hello\n") ()
  in
  let sock =
    Eio.Net.listen ~sw ~backlog:16 ~reuse_addr:true (Eio.Stdenv.net env)
      (`Tcp (Eio.Net.Ipaddr.V4.loopback, port))
  in
  (* wind down once the stream is over, so the spike exits on its own *)
  let stop, stop_u = Eio.Promise.create () in
  Eio.Fiber.fork ~sw (fun () ->
      Eio.Time.sleep clock 6.0;
      Eio.Promise.resolve stop_u ());
  Fmt.pr "spike: SSE at http://127.0.0.1:%d/stream@." port;
  Cohttp_eio.Server.run ~stop
    ~on_error:(fun e -> Fmt.epr "spike: %s@." (Printexc.to_string e))
    sock (Cohttp_eio.Server.make ~callback ())
