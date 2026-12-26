"""Binary UDP protocol codec matching firmware/src/motor_protocol.h."""

from dataclasses import dataclass
import struct
from typing import Tuple

PROTO_CMD_MAGIC = 0x4D43  # "MC"
PROTO_ACK_MAGIC = 0x4D41  # "MA"
PROTO_VERSION = 0x01

PROTO_CMD_PACKET_LEN = 16
PROTO_ACK_PACKET_LEN = 20

DEFAULT_FPGA_IP = "192.168.1.10"
DEFAULT_CTRL_PORT = 5005
DEFAULT_ECHO_PORT = 5006

WDT_MIN_MS = 50
WDT_MAX_MS = 10000
WDT_DEFAULT_MS = 1000

# Command codes
CMD_PING = 0x01
CMD_SET_MOTOR = 0x02
CMD_STOP = 0x03
CMD_HEARTBEAT = 0x04
CMD_CLEAR_FAULT = 0x05
CMD_SET_WDT = 0x06
CMD_GET_STATUS = 0x07

CMD_NAMES = {
    CMD_PING: "PING",
    CMD_SET_MOTOR: "SET_MOTOR",
    CMD_STOP: "STOP",
    CMD_HEARTBEAT: "HEARTBEAT",
    CMD_CLEAR_FAULT: "CLEAR_FAULT",
    CMD_SET_WDT: "SET_WDT",
    CMD_GET_STATUS: "GET_STATUS",
}

# Direction codes
DIR_STOP = 0x00
DIR_FWD = 0x01
DIR_REV = 0x02

DIR_NAMES = {
    DIR_STOP: "STOP",
    DIR_FWD: "FWD",
    DIR_REV: "REV",
}

# Command flags
CMD_FLAG_WDT_EN = 0x01
CMD_FLAG_ALLOW_DUP = 0x02

# ACK status codes
ACK_OK = 0x00
ERR_BAD_LEN = 0x01
ERR_BAD_MAGIC = 0x02
ERR_BAD_VERSION = 0x03
ERR_BAD_CRC = 0x04
ERR_BAD_CMD = 0x05
ERR_BAD_PARAM = 0x06
ERR_DUPLICATE_SEQ = 0x07
ERR_WDT_FAULT = 0x08

STATUS_NAMES = {
    ACK_OK: "ACK_OK",
    ERR_BAD_LEN: "ERR_BAD_LEN",
    ERR_BAD_MAGIC: "ERR_BAD_MAGIC",
    ERR_BAD_VERSION: "ERR_BAD_VERSION",
    ERR_BAD_CRC: "ERR_BAD_CRC",
    ERR_BAD_CMD: "ERR_BAD_CMD",
    ERR_BAD_PARAM: "ERR_BAD_PARAM",
    ERR_DUPLICATE_SEQ: "ERR_DUPLICATE_SEQ",
    ERR_WDT_FAULT: "ERR_WDT_FAULT",
}

# Hardware status bitmasks (ACK byte 11)
HW_BIT_WDT_FAULT = 1 << 0
HW_BIT_MOTOR_ACTIVE = 1 << 1
HW_BIT_IN1 = 1 << 2
HW_BIT_IN2 = 1 << 3
HW_BIT_PWM = 1 << 4
HW_BIT_REVERSING = 1 << 6
HW_BIT_WDT_EN = 1 << 7

_CMD_HDR_STRUCT = struct.Struct(">HBBIBBBBH")   # 14 bytes (before CRC-16)
_CMD_FULL_STRUCT = struct.Struct(">HBBIBBBBHH") # 16 bytes
_ACK_HDR_STRUCT = struct.Struct(">HBBIBBBBHHH") # 18 bytes (before CRC-16)
_ACK_FULL_STRUCT = struct.Struct(">HBBIBBBBHHHH") # 20 bytes


def crc16_ccitt(data: bytes) -> int:
    """CRC-16/CCITT-FALSE (poly=0x1021, init=0xFFFF, no reflection)."""
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            if crc & 0x8000:
                crc = ((crc << 1) ^ 0x1021) & 0xFFFF
            else:
                crc = (crc << 1) & 0xFFFF
    return crc


@dataclass
class CommandPacket:
    cmd: int
    seq: int
    direction: int = DIR_STOP
    duty: int = 0
    flags: int = CMD_FLAG_WDT_EN
    wdt_ms: int = 0
    version: int = PROTO_VERSION
    magic: int = PROTO_CMD_MAGIC
    reserved: int = 0

    def pack(self, corrupt_crc: bool = False) -> bytes:
        body = _CMD_HDR_STRUCT.pack(
            self.magic & 0xFFFF,
            self.version & 0xFF,
            self.cmd & 0xFF,
            self.seq & 0xFFFFFFFF,
            self.direction & 0xFF,
            self.duty & 0xFF,
            self.flags & 0xFF,
            self.reserved & 0xFF,
            self.wdt_ms & 0xFFFF,
        )
        crc = crc16_ccitt(body)
        if corrupt_crc:
            crc ^= 0xFFFF
        return body + struct.pack(">H", crc)


@dataclass
class AckPacket:
    status: int
    seq: int
    cmd_echo: int
    cur_dir: int
    cur_duty: int
    hw_status: int
    wdt_ms: int
    rx_ok_cnt: int
    rx_err_cnt: int
    version: int = PROTO_VERSION
    magic: int = PROTO_ACK_MAGIC
    crc16: int = 0

    @property
    def status_name(self) -> str:
        return STATUS_NAMES.get(self.status, f"UNKNOWN(0x{self.status:02X})")

    @property
    def dir_name(self) -> str:
        return DIR_NAMES.get(self.cur_dir, f"UNKNOWN({self.cur_dir})")

    @property
    def wdt_fault(self) -> bool:
        return bool(self.hw_status & HW_BIT_WDT_FAULT)

    @property
    def motor_active(self) -> bool:
        return bool(self.hw_status & HW_BIT_MOTOR_ACTIVE)

    @property
    def in1(self) -> bool:
        return bool(self.hw_status & HW_BIT_IN1)

    @property
    def in2(self) -> bool:
        return bool(self.hw_status & HW_BIT_IN2)

    @property
    def pwm_out(self) -> bool:
        return bool(self.hw_status & HW_BIT_PWM)

    @property
    def reversing(self) -> bool:
        return bool(self.hw_status & HW_BIT_REVERSING)

    @property
    def wdt_en(self) -> bool:
        return bool(self.hw_status & HW_BIT_WDT_EN)

    def pack(self) -> bytes:
        body = _ACK_HDR_STRUCT.pack(
            self.magic & 0xFFFF,
            self.version & 0xFF,
            self.status & 0xFF,
            self.seq & 0xFFFFFFFF,
            self.cmd_echo & 0xFF,
            self.cur_dir & 0xFF,
            self.cur_duty & 0xFF,
            self.hw_status & 0xFF,
            self.wdt_ms & 0xFFFF,
            self.rx_ok_cnt & 0xFFFF,
            self.rx_err_cnt & 0xFFFF,
        )
        crc = crc16_ccitt(body)
        return body + struct.pack(">H", crc)


def unpack_command(raw: bytes) -> Tuple[int, CommandPacket]:
    """Parse raw command bytes; returns (status_code, CommandPacket)."""
    empty = CommandPacket(cmd=0, seq=0)
    if len(raw) != PROTO_CMD_PACKET_LEN:
        return ERR_BAD_LEN, empty

    magic, version, cmd, seq, direction, duty, flags, reserved, wdt_ms, rx_crc = _CMD_FULL_STRUCT.unpack(raw)
    pkt = CommandPacket(
        cmd=cmd,
        seq=seq,
        direction=direction,
        duty=duty,
        flags=flags,
        wdt_ms=wdt_ms,
        version=version,
        magic=magic,
        reserved=reserved,
    )
    if magic != PROTO_CMD_MAGIC:
        return ERR_BAD_MAGIC, pkt
    if version != PROTO_VERSION:
        return ERR_BAD_VERSION, pkt
    if crc16_ccitt(raw[:-2]) != rx_crc:
        return ERR_BAD_CRC, pkt
    return ACK_OK, pkt


def unpack_ack(raw: bytes) -> AckPacket:
    """Validate and decode a 20-byte ACK packet from the FPGA."""
    if len(raw) != PROTO_ACK_PACKET_LEN:
        raise ValueError(f"Invalid ACK length: expected {PROTO_ACK_PACKET_LEN}, got {len(raw)}")
    magic, version, status, seq, cmd_echo, cur_dir, cur_duty, hw_status, wdt_ms, rx_ok, rx_err, rx_crc = (
        _ACK_FULL_STRUCT.unpack(raw)
    )
    if magic != PROTO_ACK_MAGIC:
        raise ValueError(f"Invalid ACK magic: 0x{magic:04X}")
    if version != PROTO_VERSION:
        raise ValueError(f"Unsupported ACK version: {version}")
    calc_crc = crc16_ccitt(raw[:-2])
    if calc_crc != rx_crc:
        raise ValueError(f"ACK CRC mismatch: calc=0x{calc_crc:04X}, rx=0x{rx_crc:04X}")
    return AckPacket(
        status=status,
        seq=seq,
        cmd_echo=cmd_echo,
        cur_dir=cur_dir,
        cur_duty=cur_duty,
        hw_status=hw_status,
        wdt_ms=wdt_ms,
        rx_ok_cnt=rx_ok,
        rx_err_cnt=rx_err,
        version=version,
        magic=magic,
        crc16=rx_crc,
    )
