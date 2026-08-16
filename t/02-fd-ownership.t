use v6;
use Test;

#
# Copyright © 2026 Joelle Maslak
# All Rights Reserved - See License
#

use TCP::LowLevel::Socket-Connection-Linux;
use TCP::LowLevel::Socket-Linux;

plan :skip-all("Non-Linux Host") unless $*KERNEL.name eq 'linux';

# Returns the listening socket, the socket connect() was called on, the
# connection connect() produced, and the accepted end of that connection.
sub connected-set(-->List:D) {
    my $listener = TCP::LowLevel::Socket-Linux.new(:my-host('127.0.0.1'), :my-port(0));
    $listener.socket;
    $listener.bind;
    $listener.listen;

    my $accepted = Promise.new;
    $listener.acceptor.tap: { $accepted.keep($_) };

    my $socket = TCP::LowLevel::Socket-Linux.new(:my-host('127.0.0.1'), :my-port(0));
    my $conn   = await $socket.connect('127.0.0.1', $listener.bound-port);

    return ($listener, $socket, $conn, await $accepted);
}

my $payload = buf8.new("ownership\n".encode(:encoding('ascii')));

subtest 'Finalizing the socket connect() was called on', sub {
    my ($listener, $socket, $conn, $peer) = connected-set;
    $listener.close;

    $socket.DESTROY;

    lives-ok { $conn.write($payload) }, "Wrote to the connection";
    is $peer.recv, $payload, "Peer received what was written";

    lives-ok { $conn.close }, "Connection closed";
    lives-ok { $peer.close }, "Peer closed";

    done-testing;
};

subtest 'Closing the socket connect() was called on', sub {
    my ($listener, $socket, $conn, $peer) = connected-set;
    $listener.close;

    lives-ok { $socket.close }, "Socket closed";
    is $peer.recv, buf8.new, "Peer saw the connection go away";
    lives-ok { $conn.close }, "Connection closed";

    lives-ok { $socket.DESTROY }, "Socket finalized";
    lives-ok { $conn.DESTROY }, "Connection finalized";

    lives-ok { $peer.close }, "Peer closed";

    done-testing;
};

subtest 'Finalizing the socket after the connection was closed', sub {
    my ($listener, $socket, $conn, $peer) = connected-set;
    my $released = $conn.socket-fd;

    # The listener and the accepted end stay open, so the connection holds the
    # highest descriptor. Closing it puts that number at the front of the queue
    # and the next socket is handed it.
    $conn.close;

    my $reuser = TCP::LowLevel::Socket-Linux.new(:my-host('127.0.0.1'), :my-port(0));
    is $reuser.socket, $released, "New socket reused the connection's descriptor";

    $socket.DESTROY;

    lives-ok { $reuser.bind }, "Bound the socket holding the reused descriptor";
    lives-ok { $reuser.close }, "Socket holding the reused descriptor closed";
    lives-ok { $listener.close }, "Listening socket closed";
    lives-ok { $peer.close }, "Peer closed";

    done-testing;
};

done-testing;
