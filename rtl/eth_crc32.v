`timescale 1ns / 1ps

module eth_crc32_byte (
    input  wire [31:0] crc_in,
    input  wire [7:0]  data_in,
    output reg  [31:0] crc_out
);

    integer i;
    reg [31:0] c;

    always @(*) begin
        c = crc_in;
        for (i = 0; i < 8; i = i + 1) begin
            if ((c[0] ^ data_in[i]) == 1'b1)
                c = {1'b0, c[31:1]} ^ 32'hEDB88320;
            else
                c = {1'b0, c[31:1]};
        end
        crc_out = c;
    end

endmodule
